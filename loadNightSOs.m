function SO = loadNightSOs(base, subj, nightNum, varargin)
%LOADNIGHTSOS  Load slow-oscillation detections for one night, clock-aligned.
%
%   SO = loadNightSOs(base, subj, nightNum)
%   SO = loadNightSOs(..., 'WakeCleaned', true)
%   SO = loadNightSOs(..., 'Pattern', 'AllSession_CleanAdj_MacroSOs_*_v5.mat')
%
%   Reads every AllSessionSOs file under <base>/<subj>/SO_Detection, keeps
%   only the sessions belonging to nightNum, and converts SO_start/SO_end
%   from milliseconds-since-session-start into absolute datetimes.
%
%   Alignment convention (same one the wake-removal scripts use):
%     SO_start / SO_end are in ms from the start of their session, and the
%     session start comes from <subj>_SessionList.mat, matched on SessionID
%     -- never on row position, since AllSessionSOs rows are not guaranteed
%     to be in SessionList order and may span more than one night.
%
%   SO fields:
%     .tStart, .tEnd    datetime, one entry per detected SO
%     .session          string, SessionID each SO came from
%     .device           string, device tag parsed from the filename
%     .target           string, macro channel tag parsed from the filename
%     .T0               datetime, start of the first session of this night
%     .sessions         table of the night's sessions and their SO counts
%
%   Note that a night can be only partially detected.  The .sessions table
%   reports SO counts per session including zeros, so a sparse night is
%   visible as missing coverage rather than being mistaken for a bug in
%   whatever consumes this.

p = inputParser;
addParameter(p, 'Pattern', 'AllSession_CleanAdj_MacroSOs_*_v5.mat', @(x)ischar(x)||isstring(x));
addParameter(p, 'WakeCleaned', false, @(x)islogical(x)||isnumeric(x));
addParameter(p, 'Verbose', true, @(x)islogical(x)||isnumeric(x));
parse(p, varargin{:});
wantClean = logical(p.Results.WakeCleaned);
verbose   = logical(p.Results.Verbose);

%% ---- Session list -----------------------------------------------------
slFile = fullfile(base, subj, [subj '_SessionList.mat']);
if ~isfile(slFile)
    error('loadNightSOs:noSessionList', 'Not found: %s', slFile);
end
L = load(slFile);
if ~isfield(L, 'StartDateTime')
    error('loadNightSOs:noVar', ...
        '%s does not contain StartDateTime (found: %s).', ...
        slFile, strjoin(fieldnames(L)', ', '));
end
SL = L.StartDateTime;

nightMask = ([SL.NightID] == nightNum);
if ~any(nightMask)
    error('loadNightSOs:noNight', 'No sessions with NightID == %d for %s.', ...
        nightNum, subj);
end
nightSess  = SL(nightMask);
nightIDs   = string({nightSess.SessionID});
nightTimes = [nightSess.StartDateTime];
[T0, ~]    = min(nightTimes);

%% ---- Locate detection files -------------------------------------------
soDir   = fullfile(base, subj, 'SO_Detection');
listing = dir(fullfile(soDir, char(p.Results.Pattern)));
if isempty(listing)
    error('loadNightSOs:noFiles', 'No SO files matching %s in %s', ...
        char(p.Results.Pattern), soDir);
end

% The pattern also matches this pipeline's own cleaned outputs.  Keep one
% side or the other, never both, or every SO appears twice.
isClean = contains({listing.name}, 'wake-cleaned') | ...
          contains({listing.name}, 'WakeRemoved');
listing = listing(isClean == wantClean);
if isempty(listing)
    error('loadNightSOs:noFilesAfterFilter', ...
        'No %s SO files in %s.', ternary(wantClean,'wake-cleaned','raw'), soDir);
end

%% ---- Walk files and sessions ------------------------------------------
tStart  = datetime.empty(0,1);
tEnd    = datetime.empty(0,1);
sessTag = string.empty(0,1);
devTag  = string.empty(0,1);
tgtTag  = string.empty(0,1);
counts  = zeros(numel(nightIDs),1);

for z = 1:numel(listing)
    f = fullfile(listing(z).folder, listing(z).name);
    D = load(f);
    if ~isfield(D, 'AllSessionSOs')
        warning('loadNightSOs:noStruct', 'Skipping %s (no AllSessionSOs).', ...
            listing(z).name);
        continue;
    end
    A = D.AllSessionSOs;

    % Filename carries the macro target and the device, e.g.
    % AllSession_CleanAdj_MacroSOs_TG19_device1_11_3_v5.mat
    tok = regexp(listing(z).name, 'MacroSOs_(\w+?)_(device\S*?)_v\d+', 'tokens', 'once');
    if numel(tok) == 2
        thisTgt = string(tok{1});  thisDev = string(tok{2});
    else
        thisTgt = "unknown";       thisDev = "unknown";
    end

    for j = 1:size(A,1)
        sess = string(A{j,3});
        k    = find(nightIDs == sess, 1);
        if isempty(k), continue; end     % belongs to a different night

        S = A{j,2};
        if isempty(S) || ~isfield(S,'SO_start') || isempty(S.SO_start)
            continue;
        end

        precise_start = nightTimes(k);
        s_ms = S.SO_start(:);
        e_ms = S.SO_end(:);
        if numel(s_ms) ~= numel(e_ms)
            warning('loadNightSOs:lenMismatch', ...
                '%s / %s: SO_start (%d) and SO_end (%d) differ; skipping.', ...
                listing(z).name, sess, numel(s_ms), numel(e_ms));
            continue;
        end

        ts = precise_start + seconds(s_ms/1000);
        te = precise_start + seconds(e_ms/1000);

        % Detector enforces 0.8-2 s.  Anything well outside that means the
        % units are not what we assumed, which is worth knowing loudly.
        dur = seconds(te - ts);
        odd = dur < 0.3 | dur > 5;
        if any(odd)
            warning('loadNightSOs:oddDuration', ...
                '%s / %s: %d of %d SOs fall outside 0.3-5 s (median %.2f s). Check units.', ...
                listing(z).name, sess, nnz(odd), numel(dur), median(dur));
        end

        tStart  = [tStart;  ts];                       %#ok<AGROW>
        tEnd    = [tEnd;    te];                       %#ok<AGROW>
        sessTag = [sessTag; repmat(sess, numel(ts),1)];%#ok<AGROW>
        devTag  = [devTag;  repmat(thisDev, numel(ts),1)]; %#ok<AGROW>
        tgtTag  = [tgtTag;  repmat(thisTgt, numel(ts),1)]; %#ok<AGROW>
        counts(k) = counts(k) + numel(ts);
    end
end

%% ---- Sort and report ---------------------------------------------------
[tStart, ord] = sort(tStart);
tEnd    = tEnd(ord);
sessTag = sessTag(ord);
devTag  = devTag(ord);
tgtTag  = tgtTag(ord);

SO = struct('tStart', tStart, 'tEnd', tEnd, 'session', sessTag, ...
            'device', devTag, 'target', tgtTag, 'T0', T0, ...
            'sessions', table(nightIDs(:), nightTimes(:), counts, ...
                        'VariableNames', {'SessionID','StartDateTime','nSOs'}));

if verbose
    fprintf('\n%s night%d: %d SOs across %d/%d sessions\n', ...
        subj, nightNum, numel(tStart), nnz(counts>0), numel(counts));
    disp(SO.sessions);
    if ~isempty(tStart)
        fprintf('SO span: %s to %s (%.2f h into the night)\n\n', ...
            char(tStart(1),'dd-MMM HH:mm:ss'), char(tEnd(end),'dd-MMM HH:mm:ss'), ...
            hours(tStart(1) - T0));
    end
end
end

%% -----------------------------------------------------------------------
function out = ternary(c, a, b)
if c, out = a; else, out = b; end
end
