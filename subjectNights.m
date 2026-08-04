function nights = subjectNights(base, subj)
%SUBJECTNIGHTS  Sorted unique NightIDs on record for a subject.
%
%   nights = subjectNights(base, subj)
%
%   Reads <base>/<subj>/<subj>_SessionList.mat and returns the distinct
%   NightID values, in ascending order, as a row vector.  This is how the
%   viewer discovers how many nights a subject has without any of them being
%   hardcoded: pooling every one of them is just subjectNights driving the
%   per-night staging load.

slFile = fullfile(base, subj, [subj '_SessionList.mat']);
if ~isfile(slFile)
    error('subjectNights:noSessionList', 'Not found: %s', slFile);
end
L = load(slFile);
if ~isfield(L, 'StartDateTime')
    error('subjectNights:noVar', ...
        '%s does not contain StartDateTime (found: %s).', ...
        slFile, strjoin(fieldnames(L)', ', '));
end
nights = unique([L.StartDateTime.NightID]);
nights = nights(:)';
end
