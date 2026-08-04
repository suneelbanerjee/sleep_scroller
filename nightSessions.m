function [nightIDs, nightTimes, T0] = nightSessions(base, subj, nightNum)
%NIGHTSESSIONS  Session IDs and precise start times for one or more nights.
%
%   [nightIDs, nightTimes, T0] = nightSessions(base, subj, nightNum)
%
%   Reads <base>/<subj>/<subj>_SessionList.mat and returns the sessions
%   whose NightID matches, as a string array of SessionIDs and a matching
%   datetime array of recording start times, plus T0 = the earliest.
%
%   nightNum selects which nights to include:
%     a scalar            -> that night (the original behaviour)
%     a vector            -> those nights, pooled
%     'all' | [] | "all"  -> every night on record for the subject
%
%   Sessions come back in chronological order, so pooling several nights --
%   or all of them -- lays the whole record out left-to-right on one
%   timeline.  This is the single choke point for night selection: widen the
%   set here and every loader that keys on these SessionIDs pools the extra
%   sessions automatically.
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

wantAll = (nargin < 3) || isempty(nightNum) || ...
          ((ischar(nightNum) || isstring(nightNum)) && strcmpi(string(nightNum), "all"));
if wantAll
    mask = true(size(SL));
else
    mask = ismember([SL.NightID], double(nightNum));
end

if ~any(mask)
    if wantAll, sel = "any night"; else, sel = "NightID in {" + strjoin(string(double(nightNum)), ', ') + "}"; end
    error('nightSessions:noNight', 'No sessions with %s for %s.', sel, subj);
end

ns         = SL(mask);
nightIDs   = string({ns.SessionID});
nightTimes = [ns.StartDateTime];

% Chronological order, so a multi-night pool reads left-to-right in time.
[nightTimes, ord] = sort(nightTimes);
nightIDs          = nightIDs(ord);
T0                = nightTimes(1);
end
