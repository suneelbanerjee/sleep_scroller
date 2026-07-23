%Plot Sleep Stages
load('/Volumes/FRNU/people/neel/SleepProject/d_Output/NIH059/Staging/night1/StagingSummary_night1.mat')
header = Summary(1,:);
data = Summary(2:end,:);

TrueSleep_idx = ~strcmp(data(:,4),'W');
SleepSummary = data(TrueSleep_idx,3:5); %timestamp, stage, n_epochs


