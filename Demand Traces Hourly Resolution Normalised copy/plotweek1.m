%% plot28days.m — plot the first 28 days (no functions)

filename = 'NSW_RefYear_2023_STEP_CHANGE_POE10_EV.csv';  % edit if needed

% Read table (headers preserved)
T = readtable(filename, 'VariableNamingRule','preserve');

% Use first 28 rows (or as many as available) and hours in cols 4..27
nDays = min(28, height(T));
vals  = table2array(T(1:nDays, 4:27));   % nDays x 24 numeric

% Build hourly datetime from Year/Month/Day (cols 1..3), if present
try
    Y = T{1:nDays, 1}; M = T{1:nDays, 2}; D = T{1:nDays, 3};
    dates = datetime(Y, M, D);
    t = NaT(nDays*24,1);
    k = 1;
    for r = 1:nDays
        t(k:k+23) = dates(r) + hours(0:23);
        k = k + 24;
    end
    xAxis = t;
    xLabelStr = 'Time';
    titleStr = sprintf('First 28 Days: %s – %s', datestr(t(1)), datestr(t(end)));
catch
    % Fallback to simple hour index if date columns aren’t clean
    xAxis = 1:(nDays*24);
    xLabelStr = 'Hour index';
    titleStr = sprintf('First %d Days (rows 1..%d, cols 4..27)', nDays, nDays);
end

% Stack to a single vector (nDays*24 x 1)
series = reshape(vals.', [], 1);

% ---- Plot continuous 28-day series ----
figure('Color','w','Name','First 28 Days (Hourly)');
plot(xAxis, series, 'LineWidth', 1.4);
grid on;
xlabel(xLabelStr); ylabel('Power (normalized)');
title(titleStr);

% ---- (Optional) daily overlays ----
%{
figure('Color','w','Name','Daily Overlays (First 28 Days)');
hold on;
for r = 1:nDays
    plot(0:23, vals(r,:), 'LineWidth', 1.1);
end
hold off; grid on; xlim([0 23]); xticks(0:23);
xlabel('Hour of Day'); ylabel('Power (normalized)');
title('Daily Profiles — First 28 Days');
%}

% ---- (Optional) heatmap 24×days ----
%{
figure('Color','w','Name','Heatmap (Hour vs Day)');
imagesc(1:nDays, 0:23, vals.'); set(gca,'YDir','normal'); axis tight;
xlabel('Day index (1..nDays)'); ylabel('Hour of Day');
cb = colorbar; cb.Label.String = 'Power (normalized)';
title('Heatmap — First 28 Days');
%}
