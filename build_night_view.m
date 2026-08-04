%% build_night_view.m
% Example driver for the pan-event night viewer.
%
% The assembly logic now lives in buildNightView(subj, ...), so this script
% is just a launch point.  By default buildNightView pools EVERY session a
% subject has on record onto one chronological timeline; point it at any
% subject and it discovers the nights from <subj>_SessionList.mat.
%
%   scope = buildNightView('NIH107');               % all sessions, all nights
%   scope = buildNightView('NIH059', 'Night', 1);   % just night 1
%   scope = buildNightView('NIH059', 'Night', [1 2]);
%   scope = buildNightView('NIH059', 'Base', '/some/other/d_Output');
%
% Lane order, facets, amplitude conventions and the per-modality timebase
% quirks are all documented in buildNightView and the loaders it calls.

subj  = 'NIH059';
scope = buildNightView(subj);   %#ok<NASGU>   % every session, chronological
