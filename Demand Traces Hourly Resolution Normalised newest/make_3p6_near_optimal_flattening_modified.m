function make_3p6_near_optimal_flattening_modified()
clc;

% ---------- user knobs ----------
avail_list     = [75 100];
feather_hours  = 0;            % 0 = off; 1..2 to gently smooth spikes
years_to_plot  = [2024 2040 2050];
target_month   = 7;            % July
dtH            = 1;            % hours
save_to_main   = true;         % also write a copy in the MAIN folder
verbose        = true;         % print lots of info

root = pwd;
if verbose, fprintf('Root: %s\n', root); end

% find state folders
stateDirs = dir(fullfile(root, '*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_partial_v2g'));
if isempty(stateDirs)
    error('No folders matching "*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_partial_v2g" under:\n  %s\n', root);
else
    if verbose
        fprintf('Found %d state folder(s):\n', numel(stateDirs));
        for i=1:numel(stateDirs), fprintf('  - %s\n', fullfile(stateDirs(i).folder, stateDirs(i).name)); end
    end
end

for s = 1:numel(stateDirs)
    statePath = fullfile(stateDirs(s).folder, stateDirs(s).name);
    stName    = extractBefore(stateDirs(s).name, '_RefYear_2023');
    if isempty(stName)
        warning('Could not parse state name from "%s". Skipping.', stateDirs(s).name);
        continue;
    end
    if verbose, fprintf('\n=== STATE: %s ===\n', stName); end

    scenPath = fullfile(statePath, '3p6_near_optimal_flattening');
    if ~isfolder(scenPath)
        warning('Missing scenario folder: %s', scenPath);
        continue;
    end

    % ------------------- INPUT PATHS -------------------
    allEV_csv    = fullfile(statePath, sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_allEV.csv', stName));
    mobFull_csv  = fullfile(scenPath,  sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_3p6_near_optimal_flattening_mobility_full.csv', stName));
    base_csv     = find_withoutEV_baseline(statePath, stName, root);  % may be empty

    reqMissing = false;
    if ~exist(allEV_csv,'file'),  warning('Missing allEV: %s', allEV_csv);  reqMissing = true; end
    if ~exist(mobFull_csv,'file'),warning('Missing mobility_full: %s', mobFull_csv); reqMissing = true; end
    if reqMissing, continue; end

    % ------------------- CLEAN AS REQUESTED -------------------
    % allEV & withoutEV: delete second row only
    clean_drop_second_row(allEV_csv, verbose);
    if ~isempty(base_csv)
        clean_drop_second_row(base_csv, verbose);
    end

    % mobility_full & Vflex: replace header row to "Year,Month,1..24" or "Year,Month,Day,1..24"
    force_standard_header(mobFull_csv, verbose);

    % ------------------- READ "AS-IS" (NO INNER JOIN) -------------------
    [dtU,  EVu]   = read_calendar_csv_flexible(allEV_csv);    % allEV
    [dtMob,EVmob] = read_calendar_csv_flexible(mobFull_csv);  % mobility
    if verbose
        fprintf('[read] allEV:       %s  (%d hours)\n', allEV_csv, numel(dtU));
        fprintf('[read] mobility:    %s  (%d hours)\n', mobFull_csv, numel(dtMob));
    end

    % baseline (optional)
    haveBaseline = ~isempty(base_csv);
    if haveBaseline
        [dtB, Base_woEV] = read_calendar_csv_flexible(base_csv);
        if verbose, fprintf('[read] withoutEV:   %s  (%d hours)\n', base_csv, numel(dtB)); end
    else
        Base_woEV = [];
        if verbose, fprintf('[info] withoutEV:   not found; will output EV net only.\n'); end
    end

    % --- hard-check alignment of timelines
    assert(isequal(dtU, dtMob), '[%s] Timestamps mismatch allEV vs mobility after cleaning.', stName);
    if haveBaseline
        assert(isequal(dtU, dtB), '[%s] Timestamps mismatch allEV vs withoutEV after cleaning.', stName);
    end

    % --- process each availability ---
    for a = avail_list
        vflex_csv = fullfile(scenPath, sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_3p6_near_optimal_flattening_Vflex_scaled_%d.csv', stName, a));
        if ~exist(vflex_csv,'file')
            warning('Missing Vflex_scaled_%d: %s. Skipping.', a, vflex_csv);
            continue;
        end
        force_standard_header(vflex_csv, verbose);
        [dtF, EVflex] = read_calendar_csv_flexible(vflex_csv);
        if verbose, fprintf('[read] Vflex_%d:    %s  (%d hours)\n', a, vflex_csv, numel(dtF)); end

        % check alignment with allEV timeline
        assert(isequal(dtU, dtF), '[%s avail=%d] Timestamps mismatch allEV vs Vflex after cleaning.', stName, a);

        % ---- per-year energy alignment: sum(alpha*mob + flex) == sum(allEV) ----
        dtAll = dtU; U = EVu; M = EVmob; F = EVflex;
        EVnet = zeros(size(M));
        yvec  = year(dtAll);
        Uy    = unique(yvec).';
        for Y = Uy
            idxY = (yvec == Y);
            sum_u    = sum(U(idxY))*dtH;
            sum_flex = sum(F(idxY))*dtH;
            sum_mob  = sum(M(idxY))*dtH;
            alpha    = 1.0;
            if abs(sum_mob) >= 1e-9
                alpha = (sum_u - sum_flex) / sum_mob;
            end
            EVnet(idxY) = alpha*M(idxY) + F(idxY);
        end
        if feather_hours > 0
            k  = feather_hours;
            sm = movmean(EVnet, [k k], 'Endpoints','shrink');
            for Y = Uy
                idxY = (yvec == Y);
                eOld = sum(EVnet(idxY))*dtH;
                eNew = sum(sm(idxY))*dtH;
                if abs(eNew) > 1e-9
                    sm(idxY) = sm(idxY) * (eOld/eNew);
                end
            end
            EVnet = sm;
        end

        % ---- compose final demand & save in scenario folder ----
        out_csv = fullfile(scenPath, sprintf('%s_3p6_near_optimal_flattening_controlled_demand_MW_final_%d_modified.csv', stName, a));
        if haveBaseline
            write_calendar_csv_clean(out_csv, dtAll, Base_woEV + EVnet);
            if verbose, fprintf('[write] SCEN: %s\n', out_csv); end
        else
            write_calendar_csv_clean(out_csv, dtAll, EVnet);
            if verbose, fprintf('[write] SCEN (EVnet only): %s\n', out_csv); end
        end

        % ---- optional extra copy in MAIN folder ----
        if save_to_main
            out_main = fullfile(root, sprintf('%s_3p6_near_optimal_flattening_Vflex_scaled_%d_demand_MW_final_MOD.csv', stName, a));
            if haveBaseline
                write_calendar_csv_clean(out_main, dtAll, Base_woEV + EVnet);
            else
                write_calendar_csv_clean(out_main, dtAll, EVnet);
            end
            if verbose, fprintf('[write] MAIN: %s\n', out_main); end
        end

        % ---- plots: July first week (uncontrolled EV vs composite EV) ----
        make_firstweek_subplot(dtAll, U, EVnet, years_to_plot, target_month, ...
            sprintf('%s | 3p6 near-opt | avail=%d', stName, a), scenPath, verbose);
    end
end

fprintf('\nAll done.\n');
end

% ===================== CLEANERS & IO =====================

function clean_drop_second_row(pathCSV, verbose)
T = readtable(pathCSV, 'VariableNamingRule','preserve');
if height(T) >= 2
    T(2,:) = [];
    writetable(T, pathCSV);
    if verbose, fprintf('[clean] Dropped 2nd row: %s\n', pathCSV); end
else
    if verbose, fprintf('[clean] No 2nd row to drop: %s\n', pathCSV); end
end
end

function force_standard_header(pathCSV, verbose)
T = readtable(pathCSV, 'VariableNamingRule','preserve');
W = width(T);
if W < 26
    error('File %s has fewer than 26 columns; expected Year,Month,(Day,),1..24.', pathCSV);
end
if W == 26
    hdr = [{'Year','Month'}, arrayfun(@num2str, 1:24, 'uni', 0)];
    T.Properties.VariableNames = hdr;
else
    if W > 27, T = T(:,1:27); end
    hdr = [{'Year','Month','Day'}, arrayfun(@num2str, 1:24, 'uni', 0)];
    T.Properties.VariableNames = hdr;
end
writetable(T, pathCSV);
if verbose, fprintf('[clean] Forced header (%d cols): %s\n', width(T), pathCSV); end
end

function [dtAll, yMW] = read_calendar_csv_flexible(pathCSV)
T = readtable(pathCSV, 'VariableNamingRule','preserve');
names = string(T.Properties.VariableNames);
yIdx = find(strcmpi(names,'Year') ,1); if isempty(yIdx), yIdx = 1; end
mIdx = find(strcmpi(names,'Month'),1); if isempty(mIdx), mIdx = 2; end
dIdx = find(strcmpi(names,'Day')  ,1); % may be empty

isHour = false(size(names));
for i = 1:numel(names)
    isHour(i) = ~isempty(regexp(names(i), '^\d+$', 'once'));
end
hourCols = find(isHour); if isempty(hourCols), hourCols = 4:numel(names); end
hnums = arrayfun(@(ix) str2double(names(ix)), hourCols);
[~,ord] = sort(hnums); hourCols = hourCols(ord);

Y = T{:, yIdx}; M = T{:, mIdx};
if ~isnumeric(Y), Y = str2double(string(Y)); end
if ~isnumeric(M), M = str2double(string(M)); end

if ~isempty(dIdx)
    D = T{:, dIdx}; if ~isnumeric(D), D = str2double(string(D)); end
else
    groups = findgroups(Y, M);
    D = zeros(height(T),1);
    ug = unique(groups).';
    for g = ug
        idx = (groups==g);
        D(idx) = (1:sum(idx)).';
    end
end

block = T{:, hourCols};
if ~isnumeric(block), block = str2double(string(block)); end

junk = isnan(Y) | isnan(M) | isnan(D);
if any(junk)
    Y(junk) = []; M(junk) = []; D(junk) = [];
    block(junk,:) = [];
end

H = size(block,2);
days = datetime(Y, M, D);
daysMat = repmat(days, 1, H);
hrOff   = repmat(hours(0:H-1), numel(days), 1);
tmat    = daysMat + hrOff;

dtAll = reshape(tmat.', [], 1);
yMW   = reshape(block.', [], 1);
end

function write_calendar_csv_clean(pathCSV, dtAll, yMW)
daysAll = dateshift(dtAll, 'start', 'day');
[uniqDays, ~, gi] = unique(daysAll);

H = 24; M = numel(uniqDays);
mat = NaN(M, H);

for k = 1:M
    idx = (gi == k);
    t   = dtAll(idx);
    y   = yMW(idx);

    [t, ord] = sort(t); y = y(ord);
    hh = hour(t); hh = round(hh);
    valid = (hh >= 0) & (hh <= 23);
    hh = hh(valid); y = y(valid);
    [~, firstPos] = unique(hh, 'first');
    hh = hh(firstPos); y = y(firstPos);

    cols = hh + 1;
    mat(k, cols) = y;
end

hdr = [{'Year','Month','Day'}, arrayfun(@num2str, 1:24, 'uni', 0)];
out = array2table(mat, 'VariableNames', hdr(4:end));
out = addvars(out, year(uniqDays), month(uniqDays), day(uniqDays), 'Before',1, ...
              'NewVariableNames', {'Year','Month','Day'});

writetable(out, pathCSV);
end

function p = find_withoutEV_baseline(statePath, stName, root)
cands = [
    string(fullfile(statePath, sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_withoutEV.csv', stName)))
    string(fullfile(statePath, sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_OPSO_MODELLING_PVLITE.csv', stName)))
    string(fullfile(root,     sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_withoutEV.csv', stName)))
];
p = '';
for i=1:numel(cands)
    if exist(cands(i), 'file')
        p = cands(i);
        return;
    end
end
end

function make_firstweek_subplot(dtAll, EVu, EVnet, years_to_plot, monthNum, titleStub, outDir, verbose)
for y = years_to_plot
    idx = (year(dtAll)==y & month(dtAll)==monthNum);
    if ~any(idx)
        if verbose, fprintf('[plot] %s — no July %d data; skipping plot.\n', titleStub, y); end
        continue;
    end
    t = dtAll(idx); u = EVu(idx); x = EVnet(idx);
    N = min(168, numel(t));

    f = figure('Color','w','Position',[80 80 1100 700]);
    tiledlayout(f, 2,1,'TileSpacing','compact','Padding','compact');

    nexttile; plot(t(1:N), u(1:N), 'LineWidth',1.2); grid on;
    ylabel('MW'); title(sprintf('Uncontrolled EV — first %d hours (%d-%02d)', N, y, monthNum));

    nexttile; plot(t(1:N), x(1:N), 'LineWidth',1.2); grid on;
    ylabel('MW'); xlabel('Time');
    title(sprintf('Composite EV (mob+flex) — first %d hours (%d-%02d)', N, y, monthNum));

    sgtitle(sprintf('%s', titleStub));
    png = fullfile(outDir, sprintf('%s_firstweek_%d%02d.png', regexprep(titleStub,'\s+','_'), y, monthNum));
    try, exportgraphics(f, png, 'Resolution',150); catch, saveas(f, png); end
    if verbose, fprintf('[plot] wrote %s\n', png); end
    close(f);
end
end
