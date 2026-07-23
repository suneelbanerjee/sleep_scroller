function [s_idx, e_idx, ok] = rippleEventBounds(S, fname, sess)
%RIPPLEEVENTBOUNDS  Ripple onset/offset sample indices, with cross-validation.
%
%   [s_idx, e_idx, ok] = rippleEventBounds(S, fname, sess)
%
%   Prefers `inds` -- one index vector per ripple -- because taking min and
%   max of each entry needs no assumption about how the event-locked traces
%   are centred.  Falls back to `rippleStart_logical` plus `rippleLen`.
%   Cross-checks the two whenever both are present.
%
%   Shared by the ATL and MTL ripple loaders so their notion of an event
%   boundary cannot drift apart.

s_idx = []; e_idx = []; ok = false;

haveInds  = isfield(S,'inds') && iscell(S.inds) && ~isempty(S.inds);
haveLen   = isfield(S,'rippleLen') && ~isempty(S.rippleLen);
haveStart = isfield(S,'rippleStart_logical') && ~isempty(S.rippleStart_logical);

if haveInds
    n = numel(S.inds);
    s_idx = nan(n,1); e_idx = nan(n,1);
    for i = 1:n
        v = S.inds{i};
        if isempty(v), continue; end
        s_idx(i) = min(v(:));
        e_idx(i) = max(v(:));
    end
    keep  = ~isnan(s_idx);
    s_idx = s_idx(keep);
    e_idx = e_idx(keep);

    if haveLen && numel(S.rippleLen) == n
        rl = S.rippleLen(:); rl = rl(keep);
        d  = abs((e_idx - s_idx + 1) - rl);
        if any(d > 2)
            warning('rippleEventBounds:lenMismatch', ...
                '%s / %s: inds-derived durations differ from rippleLen by up to %g samples.', ...
                fname, sess, max(d));
        end
    end
    ok = true;

elseif haveStart && haveLen
    s_idx = find(S.rippleStart_logical(:) > 0);
    rl    = S.rippleLen(:);
    if numel(s_idx) ~= numel(rl)
        warning('rippleEventBounds:countMismatch', ...
            '%s / %s: %d starts but %d lengths; skipping.', ...
            fname, sess, numel(s_idx), numel(rl));
        return;
    end
    e_idx = s_idx + rl - 1;
    ok = true;

else
    warning('rippleEventBounds:noBounds', ...
        '%s / %s: neither inds nor rippleStart_logical+rippleLen present; skipping.', ...
        fname, sess);
end
end
