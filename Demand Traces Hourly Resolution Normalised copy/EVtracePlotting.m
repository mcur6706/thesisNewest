% === CONFIG ===
states = {'NSW','QLD','SA','TAS','VIC'};
suffix = '_RefYear_2023_STEP_CHANGE_POE10_allEV.csv';

% Simulation window (July 2024 – July 2025 inclusive)
startDate = datetime(2024,7,1);
endDate   = datetime(2025,6,30,23,0,0);

for i = 1:numel(states)
    % ----- load file -----
    fname = [states{i} suffix];
    T = readtable(fname);

    % reconstruct datetime (col 1=Year, 2=Month, 3=Day)
    dates = datetime(T{:,1}, T{:,2}, T{:,3});

    % expand to hourly values
    hoursPerDay = 24;
    numDays = height(T);
    timeVec = NaT(numDays*hoursPerDay,1);
    loadVec = zeros(numDays*hoursPerDay,1);

    idx = 1;
    for d = 1:numDays
        for h = 1:hoursPerDay
            timeVec(idx) = dates(d) + hours(h-1);
            loadVec(idx) = T{d,3+h}; % hour columns start at col 4
            idx = idx + 1;
        end
    end

    % ----- filter July 2024 – July 2025 -----
    mask = (timeVec >= startDate) & (timeVec <= endDate);
    timePlot = timeVec(mask);
    loadPlot = loadVec(mask);

    % ----- plot -----
    figure('Name',states{i},'Color','w');
    plot(timePlot, loadPlot,'LineWidth',1);
    xlabel('Time');
    ylabel('EV Charging (MW)');
    title([states{i} ' EV Charging Profile (Step Change allEV)']);
    grid on;
end

%above - for plotting yearly ev trace

%% to plot weekly max 
% === CONFIG ===
states = {'NSW','QLD','SA','TAS','VIC'};
suffix = '_RefYear_2023_STEP_CHANGE_POE10_allEV.csv';

% Simulation window (July 2024 – July 2025 inclusive)
startDate = datetime(2024,7,1);
endDate   = datetime(2025,6,30,23,0,0);

for i = 1:numel(states)
    % ----- load file -----
    fname = [states{i} suffix];
    T = readtable(fname);

    % reconstruct datetime (col 1=Year, 2=Month, 3=Day)
    dates = datetime(T{:,1}, T{:,2}, T{:,3});

    % expand to hourly values
    hoursPerDay = 24;
    numDays = height(T);
    timeVec = NaT(numDays*hoursPerDay,1);
    loadVec = zeros(numDays*hoursPerDay,1);

    idx = 1;
    for d = 1:numDays
        for h = 1:hoursPerDay
            timeVec(idx) = dates(d) + hours(h-1);
            loadVec(idx) = T{d,3+h}; % hour columns start at col 4
            idx = idx + 1;
        end
    end

    % ----- filter July 2024 – July 2025 -----
    mask = (timeVec >= startDate) & (timeVec <= endDate);
    timePlot = timeVec(mask);
    loadPlot = loadVec(mask);

    % ----- group by week and take maximum -----
    [G,weekStart] = findgroups(dateshift(timePlot,'start','week'));
    weeklyMax = splitapply(@max, loadPlot, G);

    % ----- plot -----
    figure('Name',[states{i} ' weekly max'],'Color','w');
    stem(weekStart, weeklyMax,'filled','LineWidth',1.2);
    xlabel('Week starting');
    ylabel('Weekly max EV charging (MW)');
    title([states{i} ' Weekly Peak EV Charging (Jul 2024 – Jun 2025)']);
    grid on;
end

%% 
%% plot weekly max with connected curve (instead of stem) + combined overlay
weeklyMaxAll = struct();

for i = 1:numel(states)
    % reload each file
    fname = [states{i} suffix];
    T = readtable(fname);

    dates = datetime(T{:,1}, T{:,2}, T{:,3});
    hoursPerDay = 24;
    numDays = height(T);
    timeVec = NaT(numDays*hoursPerDay,1);
    loadVec = zeros(numDays*hoursPerDay,1);

    idx = 1;
    for d = 1:numDays
        for h = 1:hoursPerDay
            timeVec(idx) = dates(d) + hours(h-1);
            loadVec(idx) = T{d,3+h};
            idx = idx + 1;
        end
    end

    % filter July 2024 – July 2025
    mask = (timeVec >= startDate) & (timeVec <= endDate);
    timePlot = timeVec(mask);
    loadPlot = loadVec(mask);

    % group by week and take maximum
    [G,weekStart] = findgroups(dateshift(timePlot,'start','week'));
    weeklyMax = splitapply(@max, loadPlot, G);

    % store for combined plot
    weeklyMaxAll.(states{i}).time = weekStart;
    weeklyMaxAll.(states{i}).max  = weeklyMax;

    % plot connected line
    figure('Name',[states{i} ' weekly max line'],'Color','w');
    plot(weekStart, weeklyMax,'LineWidth',1.5);
    xlabel('Week starting');
    ylabel('Weekly max EV charging (MW)');
    title([states{i} ' Weekly Peak EV Charging (Jul 2024 – Jun 2025)']);
    grid on;
end

% combined overlay of all states
figure('Name','All states weekly max','Color','w');
hold on;
for i = 1:numel(states)
    s = states{i};
    plot(weeklyMaxAll.(s).time, weeklyMaxAll.(s).max,'LineWidth',1.5, ...
        'DisplayName',s);
end
xlabel('Week starting');
ylabel('Weekly max EV charging (MW)');
title('Weekly Peak EV Charging by State (Jul 2024 – Jun 2025)');
legend('show','Location','best');
grid on;
hold off;


