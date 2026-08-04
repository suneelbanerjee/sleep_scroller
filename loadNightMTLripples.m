function RP = loadNightMTLripples(base, subj, nightNum, varargin)
%LOADNIGHTMTLRIPPLES  Load wake-cleaned MTL (depth) ripple detections for
%   one night, clock-aligned, across every session of that night.
%
%   RP = loadNightMTLripples(base, subj, nightNum)
%   RP = loadNightMTLripples(..., 'Tag', 'wake-cleaned')
%   RP = loadNightMTLripples(..., 'SampleOffset', 1000)
%
%   SEARCH
%   MTL ripples live in per-session subdirectories with deterministic
%   filenames, one file per device:
%
%     <base>/<subj>/RippleDetection/<sessionID>/
%         <subj>-<sessionID>-mtlMacroRipples_wake-cleaned_<device>.mat
%
%   The SessionList drives the walk: every session belonging to nightNum
%   is visited, and only those.  ALL of them are loaded -- coverage differs
%   between event types, and restricting to sessions common to every layer
%   would discard real data.  Choose what to display with the Session
%   selector in the viewer.
%
%   Only wake-cleaned files are read.  When a session directory exists but
%   holds no wake-cleaned file, that is reported as a distinct status
%   ('uncleaned only' vs 'no directory'), because it means wake removal has
%   not been run for that session yet -- an actionable gap, not an absent
%   recording.
%
%   DOUBLE-TAGGED FILES
%   The RippleDetection folder already contains artifacts of a re-clean
%   glob that re-ingested its own outputs, e.g.
%     AllSession_CleanMacroRipples_wake-cleaned_wake-cleaned_TG19...
%     AllSession_CleanMacroRipples_wake-cleaned_wake-cleaned_wake-cleaned_...
%   If that ever happens to the MTL files, a naive '*wake-cleaned_*' glob
%   would load the same session two or three times and silently double or
%   triple its ripple count.  Files whose name contains the tag more than
%   once are therefore excluded and reported.
%
%   VARIABLE NAME
%   These files store their cell array as CleanRipples, colliding with the
%   ATL ripple variable.  Everything loads into a named struct and is
%   located by shape via findEventCell, so nothing enters the caller's
%   workspace and the ATL layer cannot be clobbered.
%
%   TIMEBASE
%   Same 1000-sample trim as the ATL ripples: ripplelogic is 7,196,970
%   samples where SO_raster is 7,198,970, so indices are shifted forward by
%   SampleOffset to share a clock with the SO and spindle layers.
%
%   RP fields:
%     .tStart, .tEnd  datetime per ripple
%     .amp            band amplitude (NaN where not computable)
%     .duration       seconds
%     .session        string, SessionID per ripple
%     .channel        string, depth contact label per ripple
%     .device         string, device tag per ripple
%     .T0             datetime, first session start of this night
%     .sessions       table: session, start, status, files, channels, count
%     .channels       table: channel, ripple count, session count

p = inputParser;
addParameter(p, 'Tag', 'wake-cleaned', @(x)ischar(x)||isstring(x));
addParameter(p, 'SampleOffset', 1000, @isscalar);
addParameter(p, 'AmpStat', 'peak', @(x)any(strcmpi(x,{'peak','rms'})));
addParameter(p, 'Verbose', true, @(x)islogical(x)||isnumeric(x));
parse(p, varargin{:});
tag     = char(p.Results.Tag);
sampOff = p.Results.SampleOffset;
ampStat = lower(char(p.Results.AmpStat));
verbose = logical(p.Results.Verbose);

[nightIDs, nightTimes, T0] = nightSessions(base, subj, nightNum);
ripDir = fullfile(base, subj, 'RippleDetection');

nS      = numel(nightIDs);
tStart  = datetime.empty(0,1);
tEnd    = datetime.empty(0,1);
amp     = zeros(0,1);
sessTag = string.empty(0,1);
chanTag = string.empty(0,1);
devTag  = string.empty(0,1);
counts  = zeros(nS,1);
nFileS  = zeros(nS,1);
nChanS  = zeros(nS,1);
status  = strings(nS,1);

if verbose
    fprintf('\nWalking %d %s session directories under %s\n', nS, nightLabel(nightNum), ripDir);
end

for k = 1:nS
    sess    = nightIDs(k);
    sessDir = fullfile(ripDir, char(sess));

    if ~isfolder(sessDir)
        status(k) = "no directory";
        if verbose, fprintf('  %s: no directory\n', sess); end
        continue;
    end

    % Deterministic name, globbing only over the device suffix
    glob    = sprintf('%s-%s-mtlMacroRipples_%s_*.mat', subj, sess, tag);
    listing = dir(fullfile(sessDir, glob));

    % Drop files carrying the tag more than once -- those are re-clean
    % artifacts and would double-count the session.
    if ~isempty(listing)
        nTag = cellfun(@(nm) numel(strfind(nm, tag)), {listing.name});
        if any(nTag > 1)
            bad = {listing(nTag > 1).name};
            warning('loadNightMTLripples:doubleTagged', ...
                ['%s: ignoring %d file(s) with "%s" repeated in the name ' ...
                 '(re-clean artifacts):\n    %s'], ...
                sess, numel(bad), tag, strjoin(bad, sprintf('\n    ')));
            listing = listing(nTag == 1);
        end
    end

    if isempty(listing)
        % Distinguish "not cleaned yet" from "nothing here at all"
        anyMTL = dir(fullfile(sessDir, '*MacroRipples*.mat'));
        anyMTL = anyMTL(contains({anyMTL.name}, 'tl', 'IgnoreCase', true));
        if isempty(anyMTL)
            status(k) = "no MTL files";
            if verbose, fprintf('  %s: no MTL ripple files at all\n', sess); end
        else
            status(k) = "uncleaned only";
            if verbose
                fprintf(['  %s: no %s file. Uncleaned MTL files present ' ...
                         '(wake removal not run for this session):\n    %s\n'], ...
                    sess, tag, strjoin({anyMTL.name}, sprintf('\n    ')));
            end
        end
        continue;
    end

    status(k) = "ok";
    nFileS(k) = numel(listing);
    chThisS   = string.empty(0,1);

    for z = 1:numel(listing)
        fname = listing(z).name;
        D = load(fullfile(listing(z).folder, fname));   % named struct, not base ws
        A = findEventCell(D);
        if isempty(A)
            warning('loadNightMTLripples:noCell', ...
                'Skipping %s (no Nx3 ripple cell; vars: %s).', ...
                fname, strjoin(fieldnames(D)', ', '));
            continue;
        end

        dev = "unknown";
        tok = regexp(fname, [tag '_(.+?)\.mat$'], 'tokens', 'once');
        if ~isempty(tok), dev = string(tok{1}); end

        for j = 1:size(A,1)
            % Trust the directory for the session; flag a file whose own
            % label disagrees, since that means a misfiled output.
            rowSess = string(A{j,3});
            if strlength(rowSess) > 0 && rowSess ~= sess
                warning('loadNightMTLripples:sessionMismatch', ...
                    '%s: row %d labelled %s but sits in the %s directory; using %s.', ...
                    fname, j, rowSess, sess, rowSess);
            end
            useSess = rowSess;
            if strlength(useSess) == 0, useSess = sess; end
            kk = find(nightIDs == useSess, 1);
            if isempty(kk), continue; end

            S = A{j,2};
            if isempty(S), continue; end

            validateRippleStruct(S, fname, useSess, false);
            [s_idx, e_idx, ok] = rippleEventBounds(S, fname, useSess);
            if ~ok || isempty(s_idx), continue; end
            nEv = numel(s_idx);

            ts = nightTimes(kk) + seconds((s_idx(:) + sampOff)/1000);
            te = nightTimes(kk) + seconds((e_idx(:) + sampOff)/1000);
            a  = rippleBandAmplitude(S, s_idx, e_idx, ampStat, fname, useSess);

            ch = "unknown";
            if ~isempty(A{j,1}), ch = string(A{j,1}); end
            chThisS(end+1) = ch;   %#ok<AGROW>

            tStart  = [tStart;  ts];                        %#ok<AGROW>
            tEnd    = [tEnd;    te];                        %#ok<AGROW>
            amp     = [amp;     a];                         %#ok<AGROW>
            sessTag = [sessTag; repmat(useSess, nEv, 1)];   %#ok<AGROW>
            chanTag = [chanTag; repmat(ch,      nEv, 1)];   %#ok<AGROW>
            devTag  = [devTag;  repmat(dev,     nEv, 1)];   %#ok<AGROW>
            counts(kk) = counts(kk) + nEv;
        end
    end

    nChanS(k) = numel(unique(chThisS));
    if verbose
        fprintf('  %s: %d file(s), %d channels, %d ripples\n', ...
            sess, nFileS(k), nChanS(k), counts(k));
    end
end

%% ---- Sort and summarise ------------------------------------------------
[tStart, ord] = sort(tStart);
tEnd    = tEnd(ord);
amp     = amp(ord);
sessTag = sessTag(ord);
chanTag = chanTag(ord);
devTag  = devTag(ord);

if isempty(chanTag)
    chTable = table(string.empty(0,1), zeros(0,1), zeros(0,1), ...
        'VariableNames', {'Channel','nRipples','nSessions'});
else
    [uCh, ~, ic] = unique(chanTag);
    chCounts = accumarray(ic, 1, [numel(uCh) 1]);
    chSess   = zeros(numel(uCh),1);
    for i = 1:numel(uCh)
        chSess(i) = numel(unique(sessTag(chanTag == uCh(i))));
    end
    chTable = table(uCh(:), chCounts, chSess, ...
        'VariableNames', {'Channel','nRipples','nSessions'});
end

RP = struct('tStart', tStart, 'tEnd', tEnd, 'amp', amp, ...
            'duration', seconds(tEnd - tStart), ...
            'session', sessTag, 'channel', chanTag, 'device', devTag, 'T0', T0, ...
            'sessions', table(nightIDs(:), nightTimes(:), status, nFileS, nChanS, counts, ...
                        'VariableNames', ...
                        {'SessionID','StartDateTime','Status','nFiles','nChannels','nRipples'}), ...
            'channels', chTable);

if verbose
    fprintf('\n%s %s: %d MTL ripples, %d/%d sessions, %d channels (offset +%d)\n', ...
        subj, nightLabel(nightNum), numel(tStart), nnz(counts>0), nS, height(chTable), sampOff);
    disp(RP.sessions);
    disp(RP.channels);

    nUnclean = nnz(status == "uncleaned only");
    if nUnclean > 0
        fprintf(['NOTE: %d session(s) have MTL detections but no %s file. Those are\n' ...
                 '      excluded, so this night is missing data that exists on disk in\n' ...
                 '      uncleaned form. Run the wake removal for them, or pass a\n' ...
                 '      different ''Tag'' to read what is there.\n'], nUnclean, tag);
    end
    if ~isempty(tStart)
        fprintf('Amplitude (%s): min %.3g, median %.3g, max %.3g, %d NaN\n', ...
            ampStat, min(amp), median(amp,'omitnan'), max(amp), nnz(isnan(amp)));
        fprintf('Duration: median %.0f ms, range %.0f-%.0f ms\n\n', ...
            1000*median(RP.duration), 1000*min(RP.duration), 1000*max(RP.duration));
    end
end
end