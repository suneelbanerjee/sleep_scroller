function validateRippleStruct(S, fname, sess, verbose)
%VALIDATERIPPLESTRUCT  Confirm the representations of the same events agree.
%
%   `ripplelogic` is a per-sample mask, not an event list: its sum is the
%   total number of ripple SAMPLES, which is why it reads far larger than
%   the event count.  The event count is the number of rising edges in that
%   mask, and should match rippleCnt, numel(inds), numel(rippleLen) and the
%   count of rippleStart_logical.  Separately, sum(rippleLen) should equal
%   sum(ripplelogic), and each inds entry should be exactly rippleLen
%   samples long.

if nargin < 4, verbose = false; end

counts = struct('name', {}, 'val', {});

if isfield(S,'rippleCnt') && ~isempty(S.rippleCnt)
    counts(end+1) = struct('name','rippleCnt','val',double(S.rippleCnt));
end
if isfield(S,'inds') && iscell(S.inds)
    counts(end+1) = struct('name','numel(inds)','val',numel(S.inds));
end
if isfield(S,'rippleLen') && ~isempty(S.rippleLen)
    counts(end+1) = struct('name','numel(rippleLen)','val',numel(S.rippleLen));
end
if isfield(S,'rippleStart_logical') && ~isempty(S.rippleStart_logical)
    counts(end+1) = struct('name','nnz(rippleStart_logical)', ...
                           'val',nnz(S.rippleStart_logical > 0));
end
if isfield(S,'ripplelogic') && ~isempty(S.ripplelogic)
    rl = double(S.ripplelogic(:));
    counts(end+1) = struct('name','edges(ripplelogic)', ...
                           'val',nnz(diff([0; rl]) == 1));
end

if ~isempty(counts)
    vals = [counts.val];
    if numel(unique(vals)) > 1
        parts = arrayfun(@(c) sprintf('%s=%d', c.name, c.val), counts, 'uni', 0);
        warning('validateRippleStruct:countDisagree', ...
            '%s / %s: event counts disagree (%s). Timings are not trustworthy.', ...
            fname, sess, strjoin(parts, ', '));
    end
end

if isfield(S,'rippleLen') && isfield(S,'ripplelogic') && ...
        ~isempty(S.rippleLen) && ~isempty(S.ripplelogic)
    a = sum(double(S.rippleLen(:)));
    b = sum(double(S.ripplelogic(:)));
    if a ~= b
        warning('validateRippleStruct:sampleTotalDisagree', ...
            '%s / %s: sum(rippleLen)=%g but sum(ripplelogic)=%g.', fname, sess, a, b);
    end
end

if isfield(S,'inds') && iscell(S.inds) && isfield(S,'rippleLen') && ...
        numel(S.inds) == numel(S.rippleLen)
    d = cellfun(@numel, S.inds(:)) - double(S.rippleLen(:));
    if any(d ~= 0)
        warning('validateRippleStruct:indsLenDisagree', ...
            '%s / %s: %d of %d inds entries differ from rippleLen (max %d samples).', ...
            fname, sess, nnz(d ~= 0), numel(d), max(abs(d)));
    end
end

if verbose && ~isempty(counts) && isfield(S,'ripplelogic')
    nS = sum(double(S.ripplelogic(:)));
    fprintf('    %s: %d events, %d ripple samples (%.0f ms mean)\n', ...
        sess, counts(1).val, nS, nS/max(counts(1).val,1));
end
end
