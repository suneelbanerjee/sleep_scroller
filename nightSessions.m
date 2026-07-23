function [nightIDs, nightTimes, T0] = nightSessions(base, subj, nightNum)
%NIGHTSESSIONS  Session IDs and precise start times for one night.
%
%   [nightIDs, nightTimes, T0] = nightSessions(base, subj, nightNum)
%
%   Reads <base>/<subj>/<subj>_SessionList.mat and returns the sessions
%   whose NightID matches, as a string array of SessionIDs and a matching
%   datetime array of recording start times, plus T0 = the earliest.
%
%   Every loader keys on SessionID rather than row position, because the
%   detection cell arrays are not guaranteed to be in SessionList order and
%   routinely span more than one night.

slFile = fullfile(base, subj, [subj '_SessionList.mat']);
if ~isfile(slFile)
    error('nightSessions:noSessionList', 'Not found: %s', slFile);
end
L = load(slFile);
if ~isfield(L, 'StartDateTime')
    error('nightSessions:noVar', ...
        '%s does not contain StartDateTime (found: %s).', ...
        slFile, strjoin(fieldnames(L)', ', '));
end
SL = L.StartDateTime;

mask = ([SL.NightID] == nightNum);
if ~any(mask)
    error('nightSessions:noNight', ...
        'No sessions with NightID == %d for %s.', nightNum, subj);
end
ns         = SL(mask);
nightIDs   = string({ns.SessionID});
nightTimes = [ns.StartDateTime];
T0         = min(nightTimes);
end
