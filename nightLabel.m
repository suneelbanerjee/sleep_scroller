function s = nightLabel(nightNum)
%NIGHTLABEL  Human-readable tag for a night selector.
%
%   s = nightLabel(nightNum)
%
%   Accepts the same selector the loaders take -- a scalar night number, a
%   vector of nights, or 'all'/[] meaning every night on record -- and
%   returns a string suitable for titles and log lines ('night1',
%   'nights 1,2', 'all nights').  Kept in one place so the %d that used to
%   be spread through every loader's fprintf cannot choke on 'all'.

if nargin < 1 || isempty(nightNum) || ...
        ((ischar(nightNum) || isstring(nightNum)) && strcmpi(string(nightNum), "all"))
    s = 'all nights';
elseif isscalar(nightNum)
    s = sprintf('night%d', nightNum);
else
    s = ['nights ' char(strjoin(string(nightNum(:))', ','))];
end
end
