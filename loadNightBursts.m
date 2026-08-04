function BU = loadNightBursts(base, subj, nightNum, varargin)
%LOADNIGHTBURSTS  Load Utah-array population bursts for one night.
%
%   BU = loadNightBursts(base, subj, nightNum)
%   BU = loadNightBursts(..., 'Tag', 'wake-cleaned')
%   BU = loadNightBursts(..., 'Dir', '/path/to/BurstDetection')
%   BU = loadNightBursts(..., 'Data', 'Pois_dOut')
%
%   Reads AllSessBurstDetect_<device>[_<tag>].mat, whose AllSessBurst
%   struct array holds one entry per session with fields .sess, .True_dOut
%   and .Pois_dOut.  Only sessions belonging to nightNum are kept, matched
%   on .sess against the SessionList -- never on position.
%
%   EVENT BOUNDS
%   getBurstsFullSess runs findpeaks over `unitrates` (units firing per ms)
%   with 'WidthReference','halfprom', so:
%       LOCS   = peak location, ms from session start
%       WIDTHS = full width at half prominence, ms
%       PKS    = peak height = NUMBER OF UNITS participating
%   Onset and offset are therefore LOCS -/+ WIDTHS/2.
%
%   WIDTHS was computed inside getBurstsFullSess but originally never
%   written to dOut; files predating that fix have no WIDTHS field.  Rather
%   than invent a width, those sessions are skipped with a warning naming
%   the file, since a burst drawn at a made-up duration would be
%   indistinguishable from a real one on the plot.  Pass 'FallbackWidth' in
%   ms to draw them anyway at a fixed nominal width.
%
%   HEIGHT
%   BU.nUnits is PKS: the peak height of `unitrates`, which is the sum of
%   per-unit spike trains convolved with a Gaussian and flattened at 1.  It
%   is therefore a SMOOTHED unit count, not an integer -- values like 6.42
%   are normal and do not mean 6.42 units fired.  It is proportional to
%   recruitment and fine as a bar height, but should not be reported as a
%   count.  Note also that heights are comparable within a lane only: the
%   spindle and ripple lanes carry LFP amplitudes in arbitrary units, which
%   is a different kind of quantity entirely.
%
%   DEVICES ARE NOT ARRAYS
%   "device" here is the recording device (NSP), not the Utah array.  A
%   subject with a single array can still have device1 and device2 files,
%   and if the raster passed to getBurstsFullSess was not actually
%   device-specific, both files hold detections computed from the same
%   spikes -- differing only in dataStr and filename.  Loading both then
%   doubles every burst count and halves every apparent inter-burst
%   interval, with nothing in the output looking wrong.
%
%   'DedupeDevices' (default true) compares the LOCS signature of each
%   session-and-device against the ones already loaded for that session,
%   and skips exact repeats with a warning.  Set it false to see the raw
%   duplication, or pass 'Device' to load one device explicitly.
%
%   TIMEBASE
%   `unitrates` spans the whole session, so LOCS share the SO and spindle
%   timebase with no shift (unlike ripples, which are trimmed by 1 s at
%   each end).
%
%   Session length is NOT a fixed constant: it differs by subject and
%   varies between sessions of the same night (NIH059 runs ~7,198,970 ms,
%   NIH107 ~7,203,700 and no two of its sessions agree).  The check is
%   therefore made against each subject's own session spacing, taken from
%   consecutive SessionList start times, rather than any hardcoded number.
%   Only two situations warn:
%     - unitrates LONGER than the gap to the next session, meaning the
%       session overlaps the next one and burst times cannot all be valid
%     - unitrates under half the typical span, meaning a truncated session
%   A modest shortfall against the gap is normal and expected: it is the
%   pause between recordings.  'ExpectedLen' overrides with a fixed value.
%
%   BU fields:
%     .tStart, .tEnd  datetime per burst
%     .nUnits         units participating (PKS)
%     .prominence     PROMS
%     .width          seconds
%     .session        string, SessionID per burst
%     .device         string, device tag per burst
%     .T0             datetime, first session start of this night
%     .sessions       table: session, start, status, device, nBursts, durLen

p = inputParser;
addParameter(p, 'Dir', '', @(x)ischar(x)||isstring(x));
addParameter(p, 'Tag', 'wake-cleaned', @(x)ischar(x)||isstring(x));
addParameter(p, 'Data', 'True_dOut', @(x)any(strcmpi(x,{'True_dOut','Pois_dOut'})));
addParameter(p, 'FallbackWidth', [], @(x)isempty(x)||isscalar(x));
addParameter(p, 'ExpectedLen', [], @(x)isempty(x)||isscalar(x));
addParameter(p, 'Device', '', @(x)ischar(x)||isstring(x));
addParameter(p, 'DedupeDevices', true, @(x)islogical(x)||isnumeric(x));
addParameter(p, 'Verbose', true, @(x)islogical(x)||isnumeric(x));
parse(p, varargin{:});
tag     = char(p.Results.Tag);
dataFld = char(p.Results.Data);
fbW     = p.Results.FallbackWidth;
devWant = char(p.Results.Device);
dedupe  = logical(p.Results.DedupeDevices);
verbose = logical(p.Results.Verbose);

[nightIDs, nightTimes, T0] = nightSessions(base, subj, nightNum);

%% ---- Find the burst directory -----------------------------------------
if strlength(string(p.Results.Dir)) > 0
    burstDir = char(p.Results.Dir);
else
    burstDir = fullfile(base, subj, 'BurstDetection');
    if ~isfolder(burstDir)
        % Naming of this folder has varied; look one level down for the
        % files themselves rather than guessing at another folder name.
        hits = dir(fullfile(base, subj, '**', 'AllSessBurstDetect_*.mat'));
        if isempty(hits)
            error('loadNightBursts:noDir', ...
                ['No AllSessBurstDetect_*.mat found anywhere under %s.\n' ...
                 'Pass the folder explicitly with ''Dir''.'], fullfile(base, subj));
        end
        burstDir = hits(1).folder;
        if verbose
            fprintf('Burst files located in %s\n', burstDir);
        end
    end
end

%% ---- Prefer tagged files, one per device -------------------------------
if isempty(devWant)
    devGlob = '*';
else
    devGlob = ['*' devWant '*'];
end
listing = dir(fullfile(burstDir, sprintf('AllSessBurstDetect_%s_%s.mat', devGlob, tag)));
usedTag = true;
if isempty(listing)
    listing = dir(fullfile(burstDir, sprintf('AllSessBurstDetect_%s.mat', devGlob)));
    listing = listing(~contains({listing.name}, tag));
    usedTag = false;
    if isempty(listing)
        error('loadNightBursts:noFiles', ...
            'No AllSessBurstDetect_* files in %s.', burstDir);
    end
    warning('loadNightBursts:uncleaned', ...
        ['No "_%s" burst files in %s; falling back to uncleaned detections. ' ...
         'Wake periods are NOT removed from this layer.'], tag, burstDir);
end

% Guard against the re-clean artifact seen elsewhere in this pipeline
nTag = cellfun(@(nm) numel(strfind(nm, tag)), {listing.name});
if any(nTag > 1)
    bad = {listing(nTag > 1).name};
    warning('loadNightBursts:doubleTagged', ...
        'Ignoring %d file(s) with "%s" repeated in the name:\n    %s', ...
        numel(bad), tag, strjoin(bad, sprintf('\n    ')));
    listing = listing(nTag <= 1);
end

%% ---- Walk files and sessions ------------------------------------------
nS      = numel(nightIDs);
tStart  = datetime.empty(0,1);
tEnd    = datetime.empty(0,1);
nUnits  = zeros(0,1);
proms   = zeros(0,1);
sessTag = string.empty(0,1);
devTag  = string.empty(0,1);
counts  = zeros(nS,1);
durLen  = nan(nS,1);
status  = repmat("not found", nS, 1);

% Expected span per session, from this subject's own SessionList: the gap
% to the next session start.  The final session has no successor, so it
% inherits the typical spacing of the others.
%
% When several nights are pooled onto one timeline, the gap from a night's
% last session to the next night's first session is the daytime between
% recordings -- many hours, not a session length.  Left as-is it would make
% every night's last session look "truncated" against a 14 h expectation, so
% any gap well above the typical session spacing is treated as a night
% boundary and replaced by that typical value.  For a single night there are
% no such gaps and this reduces to the original behaviour.
[~, chron]  = sort(nightTimes);
gapSec      = nan(nS,1);
gapsChron   = seconds(diff(nightTimes(chron)));
if isempty(gapsChron)
    gapSec(:) = NaN;
else
    typical                = median(gapsChron);
    gapsChron(gapsChron > 2*typical) = typical;
    gapSec(chron(1:end-1)) = gapsChron;
    gapSec(chron(end))     = typical;
end
if ~isempty(p.Results.ExpectedLen)
    gapSec(:) = p.Results.ExpectedLen/1000;
end

% Per session-and-device bookkeeping.  A single "device" column cannot
% represent a multi-array subject: assigning one would just record whichever
% file happened to be read last.
rec = struct('sess',{},'dev',{},'n',{},'sig',{});
nDup = 0;

for z = 1:numel(listing)
    fname = listing(z).name;
    D = load(fullfile(listing(z).folder, fname));
    if ~isfield(D, 'AllSessBurst')
        warning('loadNightBursts:noVar', ...
            'Skipping %s (no AllSessBurst; vars: %s).', ...
            fname, strjoin(fieldnames(D)', ', '));
        continue;
    end
    AB = D.AllSessBurst;

    dev = "unknown";
    tok = regexp(fname, 'AllSessBurstDetect_(.+?)(_wake-cleaned)?\.mat$', 'tokens', 'once');
    if ~isempty(tok), dev = string(tok{1}); end

    for i = 1:numel(AB)
        sess = string(AB(i).sess);
        k    = find(nightIDs == sess, 1);
        if isempty(k), continue; end        % different night

        if ~isfield(AB(i), dataFld) || isempty(AB(i).(dataFld))
            status(k) = "no " + string(dataFld);
            continue;
        end
        dO = AB(i).(dataFld);

        if isfield(dO,'unitrates') && ~isempty(dO.unitrates)
            durLen(k) = numel(dO.unitrates);
            gs = gapSec(k);
            if ~isnan(gs)
                if durLen(k)/1000 > gs + 1
                    warning('loadNightBursts:sessionOverlap', ...
                        ['%s / %s: unitrates spans %.1f s but the next session starts ' ...
                         '%.1f s later. Sessions overlap, so some burst times fall ' ...
                         'inside the following session.'], ...
                        fname, sess, durLen(k)/1000, gs);
                elseif durLen(k)/1000 < 0.5*gs
                    warning('loadNightBursts:sessionTruncated', ...
                        ['%s / %s: unitrates spans only %.1f s against a typical ' ...
                         '%.1f s session. Truncated recording?'], ...
                        fname, sess, durLen(k)/1000, gs);
                end
            end
        end

        if ~isfield(dO,'LOCS') || isempty(dO.LOCS)
            status(k) = "no bursts";
            continue;
        end
        L = dO.LOCS(:);

        % WIDTHS is required; see the note in the header about why a
        % fabricated width is worse than a skipped session.
        if isfield(dO,'WIDTHS') && numel(dO.WIDTHS) == numel(L)
            W = dO.WIDTHS(:);
        elseif ~isempty(fbW)
            W = repmat(fbW, numel(L), 1);
            warning('loadNightBursts:noWidths', ...
                '%s / %s: no WIDTHS field; drawing all bursts at the %g ms fallback width.', ...
                fname, sess, fbW);
        else
            warning('loadNightBursts:noWidthsSkip', ...
                ['%s / %s: no WIDTHS field (predates the getBurstsFullSess fix). ' ...
                 'Session skipped. Regenerate, or pass ''FallbackWidth''.'], fname, sess);
            status(k) = "no WIDTHS";
            continue;
        end

        P = nan(numel(L),1);
        if isfield(dO,'PKS') && numel(dO.PKS) == numel(L), P = dO.PKS(:); end
        R = nan(numel(L),1);
        if isfield(dO,'PROMS') && numel(dO.PROMS) == numel(L), R = dO.PROMS(:); end

        % Has this exact detection already arrived under another device?
        sig = [numel(L), sum(L), L(1), L(end)];
        if dedupe && ~isempty(rec)
            prior = find(string({rec.sess}) == sess);
            for q = prior(:)'
                if isequal(rec(q).sig, sig)
                    warning('loadNightBursts:duplicateDevice', ...
                        ['%s / %s: identical detections to device %s (%d bursts). ' ...
                         'One Utah array recorded across two devices produces this. ' ...
                         'Skipping the repeat -- pass ''DedupeDevices'',false to keep it.'], ...
                        fname, sess, rec(q).dev, numel(L));
                    nDup = nDup + 1;
                    sig  = [];
                    break;
                end
            end
        end
        if isempty(sig), continue; end

        ts = nightTimes(k) + seconds((L - W/2)/1000);
        te = nightTimes(k) + seconds((L + W/2)/1000);

        tStart  = [tStart;  ts];                              %#ok<AGROW>
        tEnd    = [tEnd;    te];                              %#ok<AGROW>
        nUnits  = [nUnits;  P];                               %#ok<AGROW>
        proms   = [proms;   R];                               %#ok<AGROW>
        sessTag = [sessTag; repmat(sess, numel(L), 1)];       %#ok<AGROW>
        devTag  = [devTag;  repmat(dev,  numel(L), 1)];       %#ok<AGROW>
        counts(k) = counts(k) + numel(L);
        status(k) = "ok";

        % Signature for the duplicate-content check below
        rec(end+1) = struct('sess', sess, 'dev', dev, 'n', numel(L), 'sig', sig);  %#ok<AGROW>
    end
end

%% ---- Sort and summarise ------------------------------------------------
[tStart, ord] = sort(tStart);
tEnd    = tEnd(ord);
nUnits  = nUnits(ord);
proms   = proms(ord);
sessTag = sessTag(ord);
devTag  = devTag(ord);

% Identical detections across two devices in the same session mean the
% files hold the same content, not that two arrays independently produced
% matching results.  Worth catching loudly: it silently doubles every count.
sessOf = string({rec.sess});
devsOf = string({rec.dev});
for u = unique(sessOf)
    m = find(sessOf == u);
    if numel(m) < 2, continue; end
    sigs = vertcat(rec(m).sig);
    [~, ia, ic] = unique(sigs, 'rows', 'stable');
    if numel(ia) < numel(m)
        for g = 1:numel(ia)
            dup = m(ic == g);
            if numel(dup) > 1
                warning('loadNightBursts:identicalDevices', ...
                    ['%s: devices %s have IDENTICAL LOCS signatures (%d bursts each). ' ...
                     'These files almost certainly hold the same detections, which ' ...
                     'doubles this session''s count. Check the burst files before ' ...
                     'trusting any rate.'], ...
                    u, strjoin(cellstr(devsOf(dup)), ' and '), rec(dup(1)).n);
            end
        end
    end
end

if isempty(rec)
    byDev = table(string.empty(0,1), string.empty(0,1), zeros(0,1), ...
        'VariableNames', {'SessionID','Device','nBursts'});
else
    byDev = table(sessOf(:), devsOf(:), [rec.n]', ...
        'VariableNames', {'SessionID','Device','nBursts'});
    byDev = sortrows(byDev, {'SessionID','Device'});
end

BU = struct('tStart', tStart, 'tEnd', tEnd, 'nUnits', nUnits, ...
            'prominence', proms, 'width', seconds(tEnd - tStart), ...
            'session', sessTag, 'device', devTag, 'T0', T0, ...
            'sessions', table(nightIDs(:), nightTimes(:), status, counts, ...
                durLen/1000, gapSec, ...
                'VariableNames', ...
                {'SessionID','StartDateTime','Status','nBursts', ...
                 'unitratesSec','gapToNextSec'}), ...
            'byDevice', byDev);

if verbose
    fprintf('\n%s %s: %d bursts across %d/%d sessions, %s data%s\n', ...
        subj, nightLabel(nightNum), numel(tStart), nnz(counts>0), nS, dataFld, ...
        ternary(usedTag, sprintf(' (%s)', tag), ' (UNCLEANED)'));
    disp(BU.sessions);
    fprintf('Per session and device (nBursts above are summed across devices):\n');
    disp(BU.byDevice);
    if nDup > 0
        fprintf(['NOTE: %d session-device combination(s) were skipped as exact duplicates.\n' ...
                 '      That is expected for a subject with one array recorded across two\n' ...
                 '      devices, but it is worth confirming upstream that the per-device\n' ...
                 '      raster really was meant to be identical.\n'], nDup);
    end
    if ~isempty(tStart)
        fprintf('Peak unitrates (smoothed unit count, not an integer): min %g, median %g, max %g\n', ...
            min(nUnits), median(nUnits,'omitnan'), max(nUnits));
        fprintf('Width: median %.0f ms, range %.0f-%.0f ms\n\n', ...
            1000*median(BU.width), 1000*min(BU.width), 1000*max(BU.width));
    end
end
end

%% -----------------------------------------------------------------------
function out = ternary(c, a, b)
if c, out = a; else, out = b; end
end