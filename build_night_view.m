%% build_night_view.m
% Assemble the pan-event night viewer, one layer at a time.
%
% Only the sleep-stage background is wired up so far.  Each event block
% below is a stub in the shape the loader will need to produce: a start
% time, an end time (or a single time for point events), and optionally a
% group index that splits the lane into sublanes.
%
% Times can be datetime, or numeric seconds relative to B.T0.  Everything
% downstream is agnostic to which you use.

subj    = 'NIH059';
nightID = 'night1';
base    = '/Volumes/FRNU/people/neel/SleepProject/d_Output';

%% ---- Layer 0: sleep stage background ---------------------------------
S = load(fullfile(base, subj, 'Staging', nightID, ['StagingSummary_' nightID '.mat']));
B = parseStagingSummary(S.Summary);

scope = SleepScope(B.T0, 'Name', sprintf('%s  %s', subj, nightID));
scope.setBackground(B.tStart, B.tEnd, B.stageIdx, B.stageNames, 'Alpha', 0.35);

%% ---- Layer 1: slow oscillations --------------------------------------
% SOs = load(...);
% scope.addIntervalRow('SOs', SOs.tStart, SOs.tEnd, ...
%     'Group', SOs.isDepth + 1, 'GroupNames', {'grid','depth'}, ...
%     'MinWidth', 2);

%% ---- Layer 2: spindles ------------------------------------------------
% Sp = load(...);
% scope.addIntervalRow('Spindles', Sp.tStart, Sp.tEnd, ...
%     'Group', Sp.isDepth + 1, 'GroupNames', {'grid','depth'}, ...
%     'MinWidth', 2);

%% ---- Layer 3: ATL bursts ---------------------------------------------
% Bu = load(...);
% scope.addIntervalRow('ATL bursts', Bu.tStart, Bu.tEnd, 'MinWidth', 1);

%% ---- Layer 4: ATL ripples --------------------------------------------
% AR = load(...);
% scope.addIntervalRow('ATL ripples', AR.tStart, AR.tEnd, 'MinWidth', 1);

%% ---- Layer 5: MTL ripples --------------------------------------------
% MR = load(...);
% scope.addIntervalRow('MTL ripples', MR.tStart, MR.tEnd, 'MinWidth', 1);

%% ---- Layer 6: IED / spikes as point events ---------------------------
% IED = load(...);
% scope.addPointRow('IEDs', IED.t, 'Color', [0.35 0.35 0.35], 'LineWidth', 0.5);

%% ---- Housekeeping -----------------------------------------------------
% scope.setRowVisible('IEDs', false);   % toggle without deleting
% scope.removeRow('IEDs');              % drop entirely
% scope.LanePad = 0.05; scope.relayout();
