function RP = loadNightATLripples(base, subj, nightNum, varargin)
%LOADNIGHTATLRIPPLES  Load ATL (grid) ripple detections for one night.
%
%   RP = loadNightATLripples(base, subj, nightNum)
%   RP = loadNightATLripples(..., 'File', '/full/path/to/file.mat')
%   RP = loadNightATLripples(..., 'Pattern', 'AllSession_CleanMacroRipples_*.mat')
%   RP = loadNightATLripples(..., 'SampleOffset', 1000)
%
%   TIMEBASE
%   The ripple detector trims 1 s from each end of the session, so
%   `ripplelogic` is 7,196,970 samples where `SO_raster` and `Spin_raster`
%   are 7,198,970.  Existing pipeline code reconciles this by padding:
%
%       padded = zeros(1,1000);
%       Ripple_raster = [padded, ripplelogic', padded];
%
%   Ripple sample indices therefore sit 1000 samples EARLIER than the SO
%   and spindle timebase and must be shifted forward by SampleOffset.
%   Aligning without the shift puts every ripple 1 s early -- invisible
%   across a whole night, fatal to any claim about SO phase or nesting.
%
%   RP fields:
%     .tStart, .tEnd  datetime per ripple
%     .amp            band amplitude (NaN where not computable)
%     .duration       seconds
%     .session        string, SessionID per ripple
%     .channel        string, macro channel label per ripple
%     .T0             datetime, first session start of this night
%     .sessions       table of the night's sessions and ripple counts

p = inputParser;
addParameter(p, 'File', '', @(x)ischar(x)||isstring(x));
addParameter(p, 'Pattern', 'AllSession_CleanMacroRipples_*.mat', @(x)ischar(x)||isstring(x));
addParameter(p, 'SampleOffset', 1000, @isscalar);
addParameter(p, 'AmpStat', 'peak', @(x)any(strcmpi(x,{'peak','rms'})));
addParameter(p, 'Verbose', true, @(x)islogical(x)||isnumeric(x));
parse(p, varargin{:});
sampOff = p.Results.SampleOffset;
ampStat = lower(char(p.Results.AmpStat));
verbose = logical(p.Results.Verbose);

[nightIDs, nightTimes, T0] = nightSessions(base, subj, nightNum);

ripDir = fullfile(base, subj, 'RippleDetection');
if strlength(string(p.Results.File)) > 0
    f = char(p.Results.File);
    if ~isfile(f), error('loadNightATLripples:noFile', 'Not found: %s', f); end
    listing = dir(f);
    listing(1).folder = fileparts(f);
else
    listing = dir(fullfile(ripDir, char(p.Results.Pattern)));
    if isempty(listing)
        avail = dir(fullfile(ripDir, '*.mat'));
        error('loadNightATLripples:noFiles', ...
            ['No ripple files matching %s in %s.\nFiles present:\n  %s\n' ...
             'Pass an explicit path with ''File'', or set ''Pattern''.'], ...
            char(p.Results.Pattern), ripDir, strjoin({avail.name}, sprintf('\n  ')));
    end
end

tStart  = datetime.empty(0,1);
tEnd    = datetime.empty(0,1);
amp     = zeros(0,1);
sessTag = string.empty(0,1);
chanTag = string.empty(0,1);
counts  = zeros(numel(nightIDs),1);

for z = 1:numel(listing)
    D = load(fullfile(listing(z).folder, listing(z).name));
    A = findEventCell(D);
    if isempty(A)
        warning('loadNightATLripples:noCell', ...
            'Skipping %s (no Nx3 ripple cell; vars: %s).', ...
            listing(z).name, strjoin(fieldnames(D)', ', '));
        continue;
    end

    for j = 1:size(A,1)
        sess = string(A{j,3});
        k    = find(nightIDs == sess, 1);
        if isempty(k), continue; end

        S = A{j,2};
        if isempty(S), continue; end

        validateRippleStruct(S, listing(z).name, sess, verbose);
        [s_idx, e_idx, ok] = rippleEventBounds(S, listing(z).name, sess);
        if ~ok || isempty(s_idx), continue; end
        nEv = numel(s_idx);

        ts = nightTimes(k) + seconds((s_idx(:) + sampOff)/1000);
        te = nightTimes(k) + seconds((e_idx(:) + sampOff)/1000);
        a  = rippleBandAmplitude(S, s_idx, e_idx, ampStat, listing(z).name, sess);

        ch = "unknown";
        if ~isempty(A{j,1}), ch = string(A{j,1}); end

        tStart  = [tStart;  ts];                       %#ok<AGROW>
        tEnd    = [tEnd;    te];                       %#ok<AGROW>
        amp     = [amp;     a];                        %#ok<AGROW>
        sessTag = [sessTag; repmat(sess, nEv, 1)];     %#ok<AGROW>
        chanTag = [chanTag; repmat(ch,   nEv, 1)];     %#ok<AGROW>
        counts(k) = counts(k) + nEv;
    end
end

[tStart, ord] = sort(tStart);
RP = struct('tStart', tStart, 'tEnd', tEnd(ord), 'amp', amp(ord), ...
            'duration', seconds(tEnd(ord) - tStart), ...
            'session', sessTag(ord), 'channel', chanTag(ord), 'T0', T0, ...
            'sessions', table(nightIDs(:), nightTimes(:), counts, ...
                        'VariableNames', {'SessionID','StartDateTime','nRipples'}));

if verbose
    fprintf('\n%s %s: %d ATL ripples across %d/%d sessions (offset +%d samples)\n', ...
        subj, nightLabel(nightNum), numel(tStart), nnz(counts>0), numel(counts), sampOff);
    disp(RP.sessions);
    if ~isempty(tStart)
        fprintf('Amplitude (%s): min %.3g, median %.3g, max %.3g, %d NaN\n\n', ...
            ampStat, min(RP.amp), median(RP.amp,'omitnan'), max(RP.amp), nnz(isnan(RP.amp)));
    end
end
end