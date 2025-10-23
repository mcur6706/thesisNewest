%% === CONFIG ===
fname_ev    = 'NSW_RefYear_2023_STEP_CHANGE_POE10_EV.csv';
fname_evvpp = 'NSW_RefYear_2023_STEP_CHANGE_POE10_EVVPP.csv';

% Years to plot
years = [2024 2025 2030 2035 2040 2045 2050];

%% === LOAD AND EXPAND FUNCTION ===
function [timeVec, powerVec] = load_trace(filename)
    T = readtable(filename);
    dates = datetime(T{:,1}, T{:,2}, T{:,3}); % Year, Month, Day
    numDays = height(T);
    hoursPerDay = 24;

    timeVec = NaT(numDays*hoursPerDay,1);
    powerVec = zeros(numDays*hoursPerDay,1);

    idx = 1;
    for d = 1:numDays
        for h = 1:hoursPerDay
            timeVec(idx) = dates(d) + hours(h-1);
            powerVec(idx) = T{d, 3+h}; % col 4 = hour 1
            idx = idx + 1;
        end
    end
end

%% === LOAD BOTH FILES ONCE ===
[time_ev_all, val_ev_all] = load_trace(fname_ev);
[time_evvpp_all, val_evvpp_all] = load_trace(fname_evvpp);

%% === LOOP OVER YEARS ===
for y = years
    week_start = datetime(y,7,1);
    week_end   = datetime(y,7,7,23,0,0);

    % --- filter to 1-week window ---
    mask_ev    = (time_ev_all >= week_start) & (time_ev_all <= week_end);
    mask_evvpp = (time_evvpp_all >= week_start) & (time_evvpp_all <= week_end);

    t_ev    = time_ev_all(mask_ev);
    p_ev    = val_ev_all(mask_ev);
    t_evvpp = time_evvpp_all(mask_evvpp);
    p_evvpp = val_evvpp_all(mask_evvpp);

    % --- align and compute sum ---
    common_t = intersect(t_ev, t_evvpp);
    [~, idx_ev] = ismember(common_t, t_ev);
    [~, idx_evvpp] = ismember(common_t, t_evvpp);
    p_sum = p_ev(idx_ev) + p_evvpp(idx_evvpp);

    % --- plot ---
    figure('Color','w','Position',[100 100 900 700])
    
    subplot(3,1,1)
    plot(t_ev, p_ev, 'b', 'LineWidth',1.2)
    title(sprintf('EV Fleet Trace (VIC) – %d', y))
    ylabel('Power (MW)')
    grid on
    xlim([week_start week_end])

    subplot(3,1,2)
    plot(t_evvpp, p_evvpp, 'r', 'LineWidth',1.2)
    title(sprintf('EVVPP Fleet Trace (VIC) – %d', y))
    ylabel('Power (MW)')
    grid on
    xlim([week_start week_end])

    subplot(3,1,3)
    plot(common_t, p_sum, 'k', 'LineWidth',1.5)
    title(sprintf('Total Fleet Power (EV + EVVPP) – %d', y))
    ylabel('Power (MW)')
    xlabel('Time')
    grid on
    xlim([week_start week_end])

    % optional: save figure automatically
    saveas(gcf, sprintf('VIC_EV_Traces_%d.png', y))
end
