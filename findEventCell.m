function A = findEventCell(D)
%FINDEVENTCELL  Pick out the Nx3 {label, struct, sessionID} cell array from
%   a loaded .mat regardless of what the variable happens to be called.
%
%   Detection outputs use several names for the same shape -- CleanRipples,
%   AllSessionEEGRipples, SessionMTLRipples -- and the MTL files reuse
%   CleanRipples, which is exactly why callers must load into a named
%   struct rather than into the base workspace.  Matching on shape rather
%   than name keeps the loaders working across all of them.
%
%   Returns [] if nothing matches.

A = [];
if ~isstruct(D), return; end
fn = fieldnames(D);
for i = 1:numel(fn)
    v = D.(fn{i});
    if iscell(v) && size(v,2) >= 3 && ~isempty(v) && isstruct(v{1,2})
        A = v; return;
    end
end
end
