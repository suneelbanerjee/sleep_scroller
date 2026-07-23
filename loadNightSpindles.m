function SP = loadNightSpindles(base, subj, nightNum, varargin)
%LOADNIGHTSPINDLES  Load spindle detections for one night, clock-aligned,
%   with a real band amplitude per spindle.
%
%   SP = loadNightSpindles(base, subj, nightNum)
%   SP = loadNightSpindles(..., 'Pattern', '...')
%   SP = loadNightSpindles(..., 'AmpField', 'Spinlock_raw_eeg')
%   SP = loadNightSpindles(..., 'AmpStat', 'rms')
%
%   Alignment convention (same as the SO loader and the wake-removal
%   scripts): spindle_events columns 1 and 2 are onset and offset in ms
%   from the start of their session, and the session start comes from
%   <subj>_SessionList.mat matched on SessionID -- never on row position,
%   since AllSessionSpindles rows may span more than one night.
%
%   AMPLITUDE -- read this before changing it
%   `spindles_maxAmp` is NOT an amplitude despite the name.  It holds the
%   sample index of the RMS peak; the detector computes `rms_max_values`
%   but never saves it to the struct.  Normalising bar heights by that
%   field would produce heights that rise monotonically across a session
%   purely because sample indices rise with time -- a spurious "amplitude
%   drift over the night" that looks entirely plausible.
%
%   Instead, amplitude is taken from the event-locked band-filtered trace
%   (`Spin_filtered_eeg`, nEvents x 3001 at 1 kHz, i.e. +/-1500 ms).  The
%   window is assumed to be locked to the RMS peak, so the spindle body
%   sits at the centre sample; amplitude is measured over centre
%   +/- duration/2.  Set 'AmpField' to use the raw locked trace instead,
%   or 'AmpStat' to 'rms' for mean power rather than peak deflection.
%
%   SP fields:
%     .tStart, .tEnd    datetime, one entry per spindle
%     .amp              double, band amplitude (arbitrary units, NaN if
%                       it could not be computed for that spindle)
%     .duration         seconds
%     .session          string, SessionID each spindle came from
%     .target           string, macro channel tag (from the cell array)
%     .T0               datetime, start of the first session of this night
%     .sessions         table of the night's sessions and spindle counts

p = inputParser;
addParameter(p, 'Pattern', 'AllSession_CleanMacroSpindles_WakeRemoved_*.mat', ...
    @(x)ischar(x)||isstring(x));
addParameter(p, 'AmpField', 'Spin_filtered_eeg', @(x)ischar(x)||isstring(x));
addParameter(p, 'AmpStat', 'peak', @(x)any(strcmpi(x,{'peak','rms'})));
addParameter(p, 'Verbose', true, @(x)islogical(x)||isnumeric(x));
parse(p, varargin{:});
ampField = char(p.Results.AmpField);
ampStat  = lower(char(p.Results.AmpStat));
verbose  = logical(p.Results.Verbose);

%% ---- Session list -----------------------------------------------------
slFile = fullfile(base, subj, [subj '_SessionList.mat']);
if ~isfile(slFile)
    error('loadNightSpindles:noSessionList', 'Not found: %s', slFile);
end
L = load(slFile);
if ~isfield(L, 'StartDateTime')
    error('loadNightSpindles:noVar', ...
        '%s does not contain StartDateTime (found: %s).', ...
        slFile, strjoin(fieldnames(L)', ', '));
end
SL = L.StartDateTime;

nightMask = ([SL.NightID] == nightNum);
if ~any(nightMask)
    error('loadNightSpindles:noNight', ...
        'No sessions with NightID == %d for %s.', nightNum, subj);
end
nightSess  = SL(nightMask);
nightIDs   = string({nightSess.SessionID});
nightTimes = [nightSess.StartDateTime];
T0         = min(nightTimes);

%% ---- Locate detection files -------------------------------------------
spDir   = fullfile(base, subj, 'SpindleDetection');
listing = dir(fullfile(spDir, char(p.Results.Pattern)));
if isempty(listing)
    error('loadNightSpindles:noFiles', 'No spindle files matching %s in %s', ...
        char(p.Results.Pattern), spDir);
end

%% ---- Walk files and sessions ------------------------------------------
tStart  = datetime.empty(0,1);
tEnd    = datetime.empty(0,1);
amp     = zeros(0,1);
sessTag = string.empty(0,1);
tgtTag  = string.empty(0,1);
counts  = zeros(numel(nightIDs),1);

for z = 1:numel(listing)
    f = fullfile(listing(z).folder, listing(z).name);
    D = load(f);
    if ~isfield(D, 'AllSessionSpindles')
        warning('loadNightSpindles:noStruct', ...
            'Skipping %s (no AllSessionSpindles).', listing(z).name);
        continue;
    end
    A = D.AllSessionSpindles;

    for j = 1:size(A,1)
        sess = string(A{j,3});
        k    = find(nightIDs == sess, 1);
        if isempty(k), continue; end        % different night

        S = A{j,2};
        if isempty(S) || ~isfield(S,'spindle_events') || isempty(S.spindle_events)
            continue;
        end

        ev = S.spindle_events;
        if size(ev,2) ~= 2
            warning('loadNightSpindles:badEvents', ...
                '%s / %s: spindle_events is %dx%d, expected Nx2; skipping.', ...
                listing(z).name, sess, size(ev,1), size(ev,2));
            continue;
        end
        nEv  = size(ev,1);
        s_ms = ev(:,1);
        e_ms = ev(:,2);

        % Cross-check against the separate start/end vectors when present.
        % A disagreement means the struct was sliced inconsistently
        % somewhere upstream and the timings cannot be trusted.
        if isfield(S,'spindle_starts') && numel(S.spindle_starts) == nEv
            d = max(abs(S.spindle_starts(:) - s_ms(:)));
            if d > 0
                warning('loadNightSpindles:startMismatch', ...
                    '%s / %s: spindle_starts and spindle_events col 1 differ by up to %g ms.', ...
                    listing(z).name, sess, d);
            end
        end

        precise_start = nightTimes(k);
        ts = precise_start + seconds(s_ms/1000);
        te = precise_start + seconds(e_ms/1000);

        dur = seconds(te - ts);
        odd = dur < 0.2 | dur > 4;
        if any(odd)
            warning('loadNightSpindles:oddDuration', ...
                '%s / %s: %d of %d spindles outside 0.2-4 s (median %.2f s). Check units.', ...
                listing(z).name, sess, nnz(odd), nEv, median(dur));
        end

        %% ---- Amplitude from the event-locked band trace --------------
        a = nan(nEv,1);
        if isfield(S, ampField) && ~isempty(S.(ampField))
            W = S.(ampField);
            if size(W,1) == nEv
                nW = size(W,2);
                c  = round((nW+1)/2);          % window assumed peak-locked
                for i = 1:nEv
                    half = max(round(dur(i)*1000/2), 25);   % ms -> samples
                    lo   = max(1,  c - half);
                    hi   = min(nW, c + half);
                    seg  = W(i, lo:hi);
                    if strcmp(ampStat,'rms')
                        a(i) = sqrt(mean(seg.^2));
                    else
                        a(i) = max(abs(seg));
                    end
                end
            else
                warning('loadNightSpindles:ampLenMismatch', ...
                    '%s / %s: %s has %d rows but there are %d events; amplitude left NaN.', ...
                    listing(z).name, sess, ampField, size(W,1), nEv);
            end
        else
            warning('loadNightSpindles:noAmpField', ...
                '%s / %s: no field "%s"; amplitude left NaN.', ...
                listing(z).name, sess, ampField);
        end

        tgt = "unknown";
        if size(A,2) >= 1 && ~isempty(A{j,1}), tgt = string(A{j,1}); end

        tStart  = [tStart;  ts];                          %#ok<AGROW>
        tEnd    = [tEnd;    te];                          %#ok<AGROW>
        amp     = [amp;     a];                           %#ok<AGROW>
        sessTag = [sessTag; repmat(sess, nEv, 1)];        %#ok<AGROW>
        tgtTag  = [tgtTag;  repmat(tgt,  nEv, 1)];        %#ok<AGROW>
        counts(k) = counts(k) + nEv;
    end
end

%% ---- Sort and report ---------------------------------------------------
[tStart, ord] = sort(tStart);
tEnd    = tEnd(ord);
amp     = amp(ord);
sessTag = sessTag(ord);
tgtTag  = tgtTag(ord);

SP = struct('tStart', tStart, 'tEnd', tEnd, 'amp', amp, ...
            'duration', seconds(tEnd - tStart), ...
            'session', sessTag, 'target', tgtTag, 'T0', T0, ...
            'sessions', table(nightIDs(:), nightTimes(:), counts, ...
                        'VariableNames', {'SessionID','StartDateTime','nSpindles'}));

if verbose
    fprintf('\n%s night%d: %d spindles across %d/%d sessions\n', ...
        subj, nightNum, numel(tStart), nnz(counts>0), numel(counts));
    disp(SP.sessions);
    if ~isempty(tStart)
        fprintf('Amplitude (%s of %s): min %.3g, median %.3g, max %.3g, %d NaN\n', ...
            ampStat, ampField, min(amp), median(amp,'omitnan'), max(amp), nnz(isnan(amp)));
        fprintf('Duration: median %.2f s, range %.2f-%.2f s\n\n', ...
            median(SP.duration), min(SP.duration), max(SP.duration));
    end
end
end
