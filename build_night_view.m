%% build_night_view.m
% Assemble the pan-event night viewer, one layer at a time.
%
% Time origin is the true recording start from <subj>_SessionList.mat, not
% the staging file.  SleepSEEG timestamps its first epoch a couple of
% seconds late (20:29:29 vs a 20:29:27 recording start for NIH059 night1),
% an artifact of the scoring algorithm.  Anchoring on the session list
% leaves that offset visible as a blank gap at the left edge of the
% sleep-stage band rather than absorbing it silently.
%
% Lane order is driven by 'Rank' = nominal frequency in Hz, so lanes sort
% low-to-high from the bottom and read as a frequency pyramid:
%
%     MTL ripples   Rank 95   (depth contacts)
%     ATL ripples   Rank 90   (grid)
%     spindles      Rank 14
%     SOs           Rank  1
%
% Session and channel are attached as facets, so each layer gets its own
% multi-select list in the Layers panel.

subj     = 'NIH059';
nightNum = 1;
base     = '/Volumes/FRNU/people/neel/SleepProject/d_Output';

%% ---- Time origin ------------------------------------------------------
[~, ~, T0] = nightSessions(base, subj, nightNum);

scope = SleepScope(T0, ...
    'Name', sprintf('%s  night%d', subj, nightNum), ...
    'Info', sprintf('%s   night %d', subj, nightNum));

%% ---- Layer: sleep stage (full-span background) -------------------------
St = load(fullfile(base, subj, 'Staging', sprintf('night%d', nightNum), ...
                   sprintf('StagingSummary_night%d.mat', nightNum)));
B  = parseStagingSummary(St.Summary);
scope.addBandRow('Sleep stage', B.tStart, B.tEnd, B.stageIdx, B.stageNames, ...
    'Alpha', 0.35);

%% ---- Layer: slow oscillations -----------------------------------------
SO = loadNightSOs(base, subj, nightNum);
scope.addIntervalRow('SOs', SO.tStart, SO.tEnd, ...
    'Rank',    1, ...
    'Color',   [0.20 0.55 0.35], ...
    'Session', SO.session, ...
    'MinWidth', 0);

%% ---- Layer: spindles ---------------------------------------------------
% Bar height encodes band amplitude from the event-locked filtered trace,
% NOT spindles_maxAmp -- that field holds the RMS-peak sample index despite
% its name, so scaling by it would fake an amplitude ramp across a session.
SP = loadNightSpindles(base, subj, nightNum);
scope.addIntervalRow('Spindles', SP.tStart, SP.tEnd, ...
    'Rank',    14, ...
    'Color',   [0.45 0.30 0.70], ...
    'Height',  SP.amp, ...
    'Session', SP.session, ...
    'MinWidth', 0);

%% ---- Layer: ATL ripples (grid) ----------------------------------------
% Ripple sample indices sit 1000 samples earlier than the SO/spindle
% timebase because the detector trims 1 s from each end of the session.
% The loader shifts them forward via 'SampleOffset' (default 1000).
AR = loadNightATLripples(base, subj, nightNum);
scope.addIntervalRow('ATL ripples', AR.tStart, AR.tEnd, ...
    'Rank',    90, ...
    'Color',   [0.85 0.10 0.10], ...
    'Height',  AR.amp, ...
    'Session', AR.session, ...
    'Channel', AR.channel, ...
    'MinWidth', 1);              % ~50 ms events; display-only inflation

%% ---- Layer: MTL ripples (depth) ---------------------------------------
% Per-session subdirectories, many contacts per session.  Channel is a
% facet rather than a sublane split: 16 sublanes inside a fifth of the plot
% would be two pixels each, so instead you pick contacts from the list in
% the Layers panel.
MR = loadNightMTLripples(base, subj, nightNum);
scope.addIntervalRow('MTL ripples', MR.tStart, MR.tEnd, ...
    'Rank',    95, ...
    'Color',   [0.95 0.45 0.05], ...
    'Height',  MR.amp, ...
    'Session', MR.session, ...
    'Channel', MR.channel, ...
    'MinWidth', 1);

%% ---- Layer: ATL bursts (Utah array) ------------------------------------
% Population events, not an oscillation, so Rank 40 is a placement choice
% rather than a band centre: it puts bursts between spindles and ripples.
% Move it freely.
%
% Bar height is the NUMBER OF UNITS recruited (findpeaks PKS), which is
% directly interpretable -- unlike the spindle and ripple lanes, whose
% heights are LFP amplitudes in arbitrary units.  Heights are comparable
% within a lane, never between lanes.
%
% Bounds come from LOCS -/+ WIDTHS/2.  WIDTHS was missing from files
% predating the getBurstsFullSess fix; those sessions are skipped with a
% warning rather than drawn at an invented width.
BU = loadNightBursts(base, subj, nightNum);

scope.addIntervalRow('ATL bursts', BU.tStart, BU.tEnd, ...
    'Rank',    40, ...
    'Color',   [0.85 0.45 0.10], ...
    'Height',  BU.nUnits, ...
    'Session', BU.session, ...
    'Device',  BU.device, ...
    'MinWidth', 0);

%% ---- Layers to come ----------------------------------------------------

%% ---- Open on the SO extent --------------------------------------------
scope.fitToRow('SOs');

%% ---- Housekeeping ------------------------------------------------------
% scope.setFacet('MTL ripples', 'Channel', ["TT1" "TT2" "TT3"]);
% scope.setScaleByAmp('Spindles', false);
% scope.setRowVisible('ATL ripples', false);
% scope.LaneSlots = 6; scope.relayout();