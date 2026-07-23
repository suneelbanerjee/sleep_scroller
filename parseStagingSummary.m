function B = parseStagingSummary(Summary, epochSec)
%PARSESTAGINGSUMMARY  Turn a SleepSEEG Summary cell array into a bout struct.
%
%   B = parseStagingSummary(Summary)
%   B = parseStagingSummary(Summary, epochSec)
%
%   Summary : cell array saved as StagingSummary_<nightID>.mat by SleepSEEG.
%             Columns {file, date, start time, stage name, #epochs}.
%             Accepts the raw array with its header row, or one already
%             stripped to bouts only.
%   epochSec: scoring epoch length in seconds (default 30).
%
%   B fields:
%     .tStart      datetime, start of each stage bout
%     .tEnd        datetime, end of each stage bout
%     .stage       string, stage label per bout
%     .stageIdx    index into B.stageNames
%     .nEpochs     epochs per bout
%     .stageNames  {'W','R','N1','N2','N3'}
%     .T0          datetime of the first bout (time origin for the viewer)
%
%   Nothing here knows about plotting -- this is just the import step.

if nargin < 2 || isempty(epochSec), epochSec = 30; end

if isempty(Summary)
    error('parseStagingSummary:empty', 'Summary is empty.');
end

% Header row still present?  Col 5 holds text there, an epoch count otherwise.
if ischar(Summary{1,5}) || isstring(Summary{1,5})
    Summary = Summary(2:end,:);
end
nBout = size(Summary,1);

% SleepSEEG blanks the date whenever it repeats the row above -> forward-fill
dateStr = strtrim(string(Summary(:,2)));
for ii = 2:nBout
    if strlength(dateStr(ii)) == 0
        dateStr(ii) = dateStr(ii-1);
    end
end
timeStr = strtrim(string(Summary(:,3)));

tStart = datetime(dateStr + " " + timeStr, 'InputFormat','dd-MMM-yyyy HH:mm:ss');
if any(isnat(tStart))
    error('parseStagingSummary:badTime', ...
        'Could not parse %d date/time entries -- check the format in cols 2-3.', ...
        nnz(isnat(tStart)));
end

% Safety net in case a midnight rollover was not re-printed in the date column
for ii = 2:nBout
    if tStart(ii) < tStart(ii-1)
        tStart(ii:end) = tStart(ii:end) + days(1);
    end
end

nEpochs = cell2mat(Summary(:,5));
tEnd    = tStart + seconds(epochSec * nEpochs);

stageNames = {'W','R','N1','N2','N3'};
stage      = strtrim(string(Summary(:,4)));
[tf, idx]  = ismember(stage, stageNames);
if ~all(tf)
    error('parseStagingSummary:badStage', 'Unrecognized stage label(s): %s', ...
        strjoin(unique(stage(~tf)), ', '));
end

% Bout end should equal the next bout start unless the recording is
% discontinuous.  Worth knowing about before you trust the time axis.
gaps = seconds(tStart(2:end) - tEnd(1:end-1));
bad  = abs(gaps) > epochSec/2;
if any(bad)
    warning('parseStagingSummary:gaps', ...
        '%d discontinuities between bouts (max %.1f s) -- likely a file boundary.', ...
        nnz(bad), max(abs(gaps)));
end

B = struct( ...
    'tStart',     tStart, ...
    'tEnd',       tEnd, ...
    'stage',      stage, ...
    'stageIdx',   idx, ...
    'nEpochs',    nEpochs, ...
    'stageNames', {stageNames}, ...
    'T0',         tStart(1));
end
