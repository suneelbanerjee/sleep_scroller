function amp = rippleBandAmplitude(S, s_idx, e_idx, ampStat, fname, sess)
%RIPPLEBANDAMPLITUDE  Per-ripple amplitude from the band-filtered trace.
%
%   amp = rippleBandAmplitude(S, s_idx, e_idx, ampStat, fname, sess)
%
%   Measures over each ripple's own sample range in `eeg_rip_Filt`, so no
%   assumption is needed about how rip_locked_* traces are centred.
%
%   ampStat 'peak' -> max(abs(.)), the largest deflection in the band
%   ampStat 'rms'  -> sqrt(mean(.^2)), band power, less sensitive to a
%                     single large cycle
%
%   Returns NaN for any ripple whose amplitude could not be computed.
%
%   Note the band: these traces are filtered at 80-120 Hz by
%   Ripple_BP_FIR.m, which is narrower than the 80-250 Hz used in much of
%   the ripple-diversity literature.  Amplitude is fine; any attempt to
%   measure intra-ripple FREQUENCY from this trace will be compressed
%   against the passband ceiling and should use raw_eeg re-filtered wider.

if nargin < 4 || isempty(ampStat), ampStat = 'peak'; end
ampStat = lower(char(ampStat));

nEv = numel(s_idx);
amp = nan(nEv,1);

if ~isfield(S,'eeg_rip_Filt') || isempty(S.eeg_rip_Filt)
    warning('rippleBandAmplitude:noField', ...
        '%s / %s: no eeg_rip_Filt; amplitude left NaN.', fname, sess);
    return;
end

W  = S.eeg_rip_Filt(:)';
nW = numel(W);
for i = 1:nEv
    lo = max(1,  round(s_idx(i)));
    hi = min(nW, round(e_idx(i)));
    if hi < lo, continue; end
    seg = W(lo:hi);
    if strcmp(ampStat,'rms')
        amp(i) = sqrt(mean(seg.^2));
    else
        amp(i) = max(abs(seg));
    end
end
end
