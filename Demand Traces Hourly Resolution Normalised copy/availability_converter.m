% build_availability_full.m
% Reads seasonal weekly profiles (ignores first row) and expands to 01/07/2024 → 01/07/2025

%% --- Load the weekly seasonal profiles ---
inFile  = 'seasonal_availability.csv';
outFile = 'availability_full.csv';

% Skip the first row
T = readtable(inFile, 'VariableNamingRule','preserve', 'NumHeaderLines',1);

varNamesRaw = T.Properties.VariableNames;
varNames = lower(regexprep(varNamesRaw, '\s+', ''));

assert(height(T) >= 168, 'Expected at least 168 rows (168 hours).');

findCol = @(primary, aliases) local_find_col(varNames, primary, aliases);

idxSummer = findCol('summer', {'djf'});
idxAutumn = findCol('autumn', {'fall','mam'});
idxWinter = findCol('winter', {'jja'});
idxSpring = findCol('spring', {'son'});

weekSummer = T{1:168, idxSummer};
weekAutumn = T{1:168, idxAutumn};
weekWinter = T{1:168, idxWinter};
weekSpring = T{1:168, idxSpring};

%% --- Build hourly timeline ---
tStart = datetime(2024,7,1,0,0,0);
tEnd   = datetime(2025,7,1,0,0,0);
timeGrid = (tStart:hours(1):tEnd - hours(1))';
N = numel(timeGrid);
values = zeros(N,1);

seasonOf = @(dt) local_season(month(dt));
getWeek = @(s) switch_season_to_week(s, weekSummer, weekAutumn, weekWinter, weekSpring);

i = 1;
while i <= N
    s = seasonOf(timeGrid(i));
    j = i;
    while j <= N && seasonOf(timeGrid(j)) == s
        j = j + 1;
    end
    segLen = j - i;
    wk = getWeek(s);
    values(i:j-1) = local_repeat_truncate(wk, segLen);
    i = j;
end

hour_of_year = (1:N)';
dt = timeGrid;
dt.Format = 'yyyy-MM-dd HH:mm';
outTbl = table(hour_of_year, dt, values, ...
    'VariableNames', {'hour_of_year','date','value'});

writetable(outTbl, outFile);
fprintf('Wrote %s with %d rows.\n', outFile, height(outTbl));

%% ====== Local helper functions ======

function idx = local_find_col(varNames, primary, aliases)
    idx = find(strcmp(varNames, primary), 1);
    if ~isempty(idx), return; end
    idx = find(contains(varNames, primary), 1);
    if ~isempty(idx), return; end
    for k = 1:numel(aliases)
        a = aliases{k};
        idx = find(strcmp(varNames, a), 1);
        if ~isempty(idx), return; end
        idx = find(contains(varNames, a), 1);
        if ~isempty(idx), return; end
    end
    error('Could not find a column for "%s". Headers: %s', ...
        primary, strjoin(varNames, ', '));
end

function s = local_season(m)
    if any(m == [12 1 2]), s = 1;
    elseif any(m == [3 4 5]), s = 2;
    elseif any(m == [6 7 8]), s = 3;
    else, s = 4;
    end
end

function wk = switch_season_to_week(s, wSum, wAut, wWin, wSpr)
    switch s
        case 1, wk = wSum;
        case 2, wk = wAut;
        case 3, wk = wWin;
        case 4, wk = wSpr;
    end
end

function out = local_repeat_truncate(pattern168, L)
    reps = ceil(L / 168);
    out = repmat(pattern168(:), reps, 1);
    out = out(1:L);
end

% plot_availability_full.m
% plot_availability_full.m
% Plots the entire 01/07/2024 → 01/07/2025 availability profile
% and saves the figure to both .fig and .png files.

%% --- Read data ---
T = readtable('availability_full.csv', 'DatetimeType','datetime');
T(1,:) = [];  % ignore first row if it contains headers or junk

%% --- Plot ---
fig = figure('Color','w', 'Position',[100 100 1000 400]);
plot(T.date, T.value, 'LineWidth', 0.8);
grid on;

xlim([datetime(2024,7,1) datetime(2025,7,1)]);
xlabel('Date');
ylabel('Availability Value');
title('Seasonal Availability (01/07/2024 – 01/07/2025)');

ax = gca;
ax.XTick = datetime(2024,7,1):calmonths(1):datetime(2025,7,1);
ax.XTickLabelRotation = 0;
ax.XAxis.TickLabelFormat = 'MMM yyyy';

%% --- Save the figure ---
saveas(fig, 'availability_full.fig');   % MATLAB figure format
exportgraphics(fig, 'availability_full.png', 'Resolution', 300);  % high-res PNG

fprintf('Plot saved as availability_full.fig and availability_full.png\n');
