function scope = buildNightView(subj, varargin)
%BUILDNIGHTVIEW  Pan-event sleep viewer for any subject, all sessions pooled.
%
%   scope = buildNightView(subj)
%   scope = buildNightView(subj, 'Night', 1)
%   scope = buildNightView(subj, 'Night', [1 2])
%   scope = buildNightView(subj, 'Base', '/path/to/d_Output')
%
%   Assembles the layered viewer for SUBJ.  By default every session the
%   subject has on record is pooled onto ONE chronological timeline, so the
%   whole study reads left-to-right in real clock time; pass 'Night' to
%   restrict to a single night (the old single-night behaviour) or a subset.
%   Nothing about the subject or the night count is hardcoded -- point it at
%   any subject folder under <Base> and it discovers the rest from
%   <subj>_SessionList.mat.
%
%   Time origin is the true recording start from <subj>_SessionList.mat, not
%   the staging file.  SleepSEEG timestamps its first epoch a couple of
%   seconds late (20:29:29 vs a 20:29:27 recording start for NIH059 night1),
%   an artifact of the scoring algorithm.  Anchoring on the session list
%   leaves that offset visible as a blank gap at the left edge of the
%   sleep-stage band rather than absorbing it silently.  When several nights
%   are pooled, T0 is the earliest session across all of them and the
%   daytime gaps between nights appear as empty stretches on the axis.
%
%   Lane order is driven by 'Rank' = nominal frequency in Hz, so lanes sort
%   low-to-high from the bottom and read as a frequency pyramid:
%
%       MTL ripples   Rank 95   (depth contacts)
%       ATL ripples   Rank 90   (grid)
%       spindles      Rank 14
%       SOs           Rank  1
%
%   Session and channel are attached as facets, so each layer gets its own
%   multi-select list in the Layers panel.
%
%   Each detection layer is best-effort: a subject missing a modality (no
%   burst files, no MTL directories, ...) is reported with a warning and its
%   layer skipped, rather than aborting the whole view.  That is what lets a
%   single call open cleanly for "any subject in the dataset".

p = inputParser;
addParameter(p, 'Night', 'all');
addParameter(p, 'Base', '/Volumes/FRNU/people/neel/SleepProject/d_Output', ...
    @(x)ischar(x)||isstring(x));
parse(p, varargin{:});
nightNum = p.Results.Night;
base     = char(p.Results.Base);
subj     = char(subj);

%% ---- Time origin ------------------------------------------------------
[~, ~, T0] = nightSessions(base, subj, nightNum);

nlab  = nightLabel(nightNum);
scope = SleepScope(T0, ...
    'Name', sprintf('%s  %s', subj, nlab), ...
    'Info', sprintf('%s   %s', subj, nlab));

%% ---- Layer: sleep stage (full-span background) ------------------------
% Staging is stored per night on disk, so pool every requested night's
% StagingSummary onto the shared clock.  A night with no summary file is
% skipped inside loadPooledStaging with a warning.
B = loadPooledStaging(base, subj, nightNum);
if ~isempty(B.tStart)
    scope.addBandRow('Sleep stage', B.tStart, B.tEnd, B.stageIdx, B.stageNames, ...
        'Alpha', 0.35);
else
    warning('buildNightView:noStaging', ...
        'No staging found for %s %s; stage band omitted.', subj, nlab);
end

%% ---- Detection layers -------------------------------------------------
% Each is guarded so one missing modality does not sink the whole view.
addLayer('SOs',         @addSOs);
addLayer('Spindles',    @addSpindles);
addLayer('ATL ripples', @addATLripples);
addLayer('MTL ripples', @addMTLripples);
addLayer('ATL bursts',  @addBursts);

%% ---- Open on the SO extent -------------------------------------------
% Harmless no-op (just a warning) if the SO layer was skipped.
scope.fitToRow('SOs');

%% ---- Housekeeping ------------------------------------------------------
% scope.setFacet('MTL ripples', 'Channel', ["TT1" "TT2" "TT3"]);
% scope.setScaleByAmp('Spindles', false);
% scope.setRowVisible('ATL ripples', false);
% scope.LaneSlots = 6; scope.relayout();

%% ===================================================================
%  Nested layer builders -- each captures scope/base/subj/nightNum.
%% ===================================================================
    function addSOs()
        s = loadNightSOs(base, subj, nightNum);
        scope.addIntervalRow('SOs', s.tStart, s.tEnd, ...
            'Rank',    1, ...
            'Color',   [0.20 0.55 0.35], ...
            'Session', s.session, ...
            'MinWidth', 0);
    end

    function addSpindles()
        % Bar height encodes band amplitude from the event-locked filtered
        % trace, NOT spindles_maxAmp -- that field holds the RMS-peak sample
        % index despite its name, so scaling by it would fake an amplitude
        % ramp across a session.
        s = loadNightSpindles(base, subj, nightNum);
        scope.addIntervalRow('Spindles', s.tStart, s.tEnd, ...
            'Rank',    14, ...
            'Color',   [0.45 0.30 0.70], ...
            'Height',  s.amp, ...
            'Session', s.session, ...
            'MinWidth', 0);
    end

    function addATLripples()
        % Ripple sample indices sit 1000 samples earlier than the SO/spindle
        % timebase because the detector trims 1 s from each end of the
        % session.  The loader shifts them forward via 'SampleOffset'.
        s = loadNightATLripples(base, subj, nightNum);
        scope.addIntervalRow('ATL ripples', s.tStart, s.tEnd, ...
            'Rank',    90, ...
            'Color',   [0.85 0.10 0.10], ...
            'Height',  s.amp, ...
            'Session', s.session, ...
            'Channel', s.channel, ...
            'MinWidth', 1);            % ~50 ms events; display-only inflation
    end

    function addMTLripples()
        % Per-session subdirectories, many contacts per session.  Channel is
        % a facet rather than a sublane split: 16 sublanes inside a fifth of
        % the plot would be two pixels each, so instead you pick contacts
        % from the list in the Layers panel.
        s = loadNightMTLripples(base, subj, nightNum);
        scope.addIntervalRow('MTL ripples', s.tStart, s.tEnd, ...
            'Rank',    95, ...
            'Color',   [0.95 0.45 0.05], ...
            'Height',  s.amp, ...
            'Session', s.session, ...
            'Channel', s.channel, ...
            'MinWidth', 1);
    end

    function addBursts()
        % Population events, not an oscillation, so Rank 40 is a placement
        % choice: it puts bursts between spindles and ripples.  Bar height is
        % the NUMBER OF UNITS recruited (findpeaks PKS), directly
        % interpretable -- unlike the spindle and ripple lanes, whose heights
        % are LFP amplitudes in arbitrary units.  Heights are comparable
        % within a lane, never between lanes.
        s = loadNightBursts(base, subj, nightNum);
        scope.addIntervalRow('ATL bursts', s.tStart, s.tEnd, ...
            'Rank',    40, ...
            'Color',   [0.85 0.45 0.10], ...
            'Height',  s.nUnits, ...
            'Session', s.session, ...
            'Device',  s.device, ...
            'MinWidth', 0);
    end
end

%% =====================================================================
function addLayer(name, fn)
%ADDLAYER  Run a layer builder, downgrading any failure to a warning.
try
    fn();
catch ME
    warning('buildNightView:layerFailed', ...
        'Skipping "%s" layer: %s', name, ME.message);
end
end

%% =====================================================================
function B = loadPooledStaging(base, subj, nightNum)
%LOADPOOLEDSTAGING  Parse and pool SleepSEEG staging across the night(s).
if (ischar(nightNum) || isstring(nightNum)) && strcmpi(string(nightNum), "all") ...
        || isempty(nightNum)
    nights = subjectNights(base, subj);
else
    nights = unique(double(nightNum));
end

tStart   = datetime.empty(0,1);
tEnd     = datetime.empty(0,1);
stageIdx = zeros(0,1);
stage    = string.empty(0,1);
stageNames = {'W','R','N1','N2','N3'};

for n = nights(:)'
    f = fullfile(base, subj, 'Staging', sprintf('night%d', n), ...
                 sprintf('StagingSummary_night%d.mat', n));
    if ~isfile(f)
        warning('buildNightView:noStagingFile', ...
            'No staging summary for %s night%d; skipping its stage band.', subj, n);
        continue;
    end
    S = load(f);
    if ~isfield(S, 'Summary')
        warning('buildNightView:noSummaryVar', ...
            '%s has no Summary variable; skipping.', f);
        continue;
    end
    Bn = parseStagingSummary(S.Summary);
    tStart   = [tStart;   Bn.tStart(:)];      %#ok<AGROW>
    tEnd     = [tEnd;     Bn.tEnd(:)];        %#ok<AGROW>
    stageIdx = [stageIdx; Bn.stageIdx(:)];    %#ok<AGROW>
    stage    = [stage;    Bn.stage(:)];       %#ok<AGROW>
end

[tStart, ord] = sort(tStart);
B = struct('tStart', tStart, 'tEnd', tEnd(ord), ...
           'stageIdx', stageIdx(ord), 'stage', stage(ord), ...
           'stageNames', {stageNames});
end
