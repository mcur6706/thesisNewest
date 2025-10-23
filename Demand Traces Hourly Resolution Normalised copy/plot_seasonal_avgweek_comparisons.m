function plot_seasonal_avgweek_comparisons()
% Seasonal average-week comparisons for each STATE / SCENARIO / Vflex (50/75/100)
% and YEAR in [2025 2035 2050].
%
% Columns in each 4x3 figure:
%   1) Original EV (MW)           -> {STATE}_RefYear_2023_STEP_CHANGE_POE10_EV.csv
%   2) Controlled charging (MW)   -> {STATE}_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_reshapedCharging/
%                                      {STATE}_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_{scenarioToken}_MW.csv
%   3) Partial V2G composite (MW) -> {STATE}_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_partial_v2g/{SCENARIO}/
%                                      {STATE}_..._{SCENARIO}_Vflex_scaled_{50|75|100}_composite_MW.csv
%
% Rows (seasons): Summer (DJF), Autumn (MAM), Winter (JJA), Spring (SON)

clc;
root   = pwd;
scales = [50 75 100];
years  = [2025 2035 2050];
seasonNames = {'Summer (DJF)','Autumn (MAM)','Winter (JJA)','Spring (SON)'};

% Find state V2G folders
stateDirs = dir(fullfile(root, '*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_partial_v2g'));
stateDirs = stateDirs([stateDirs.isdir]);
assert(~isempty(stateDirs), 'No "*_EV_normalised_partial_v2g" folders found under: %s', root);

for sd = 1:numel(stateDirs)
    v2gStatePath = fullfile(stateDirs(sd).folder, stateDirs(sd).name);

    % Parse state token (NSW/QLD/VIC/SA/TAS)
    tok = regexp(stateDirs(sd).name, '^([A-Z]{2,3})_RefYear_2023_', 'tokens', 'once');
    if isempty(tok), warning('Skip (cannot parse state): %s', stateDirs(sd).name); continue; end
    state = tok{1};

    % Files/folders
    rawEVfile = fullfile(root, sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV.csv', state));
    if ~isfile(rawEVfile)
        warning('[%s] Missing original EV file: %s', state, rawEVfile);
        continue;
    end
    Traw = read_table_ev(rawEVfile);   % MW

    ccFolder = fullfile(root, sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_reshapedCharging', state));
    if ~isfolder(ccFolder)
        warning('[%s] Missing reshapedCharging folder: %s', state, ccFolder);
        continue;
    end

    % Scenario folders (under V2G path)
    scenDirs = dir(fullfile(v2gStatePath, '3p*'));
    scenDirs = scenDirs([scenDirs.isdir]);
    if isempty(scenDirs)
        warning('No scenario folders under: %s', v2gStatePath);
        continue;
    end

    for k = 1:numel(scenDirs)
        scenName = scenDirs(k).name;                 % e.g., 3p1_solar_soak_evening_v2g
        scenPathV2G = fullfile(scenDirs(k).folder, scenName);
        v2gPrefix = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_%s_', state, scenName);

        % --- Coordinated charging (MW) CSV (mapped name) ---
        ccCsv = find_cc_csv(ccFolder, state, scenName);
        if isempty(ccCsv)
            warning('[%s | %s] Missing controlled (MW) CSV in: %s', state, scenName, ccFolder);
            continue;
        end
        Tctrl = read_table_ev(ccCsv);  % MW

        for sc = scales
            % Partial V2G composite (MW) for this participation
            v2gMW = fullfile(scenPathV2G, sprintf('%sVflex_scaled_%d_composite_MW.csv', v2gPrefix, sc));
            if ~isfile(v2gMW)
                warning('[%s | %s | %d%%] Missing partial V2G composite (MW): %s', state, scenName, sc, v2gMW);
                continue;
            end
            Tv2g = read_table_ev(v2gMW);  % MW

            % Align the three tables by date (inner join intersection)
            [TrawA, TctrlA] = align_by_date(Traw, Tctrl);
            [TrawA, Tv2gA ] = align_by_date(TrawA, Tv2g);

            if height(TrawA) < 14
                warning('[%s | %s | %d%%] Very few overlapping days after alignment.', state, scenName, sc);
            end

            % Hour columns
            hourCols = 4:min([27, width(TrawA), width(TctrlA), width(Tv2gA)]);

            for Y = years
                % Average seasonal weeks (168x1 each)
                avgRaw  = seasonal_avgweeks(TrawA,  Y, hourCols);
                avgCtrl = seasonal_avgweeks(TctrlA, Y, hourCols);
                avgV2G  = seasonal_avgweeks(Tv2gA,  Y, hourCols);

                % Common y-limits across all 12 subplots
                allVals = [avgRaw{:} avgCtrl{:} avgV2G{:}];
                ymax = max(allVals, [], 'all', 'omitnan');
                ymin = min(allVals, [], 'all', 'omitnan');
                pad  = 0.02 * max(1, ymax - ymin);
                yl   = [ymin - pad, ymax + pad];

                % ---- Plot 4x3 tiled layout ----
                fig = figure('Visible','off','Position',[100 60 1400 1100]);
                tl  = tiledlayout(4,3,'TileSpacing','compact','Padding','compact');

                for si = 1:4
                    % Col 1: Original EV (MW)
                    nexttile;
                    plot(avgRaw{si}, 'LineWidth', 1.4);
                    grid on; box on; ylim(yl);
                    ylabel('Power (MW)'); xlabel('Hour of week (1–168)');
                    title(sprintf('%s — Original EV', seasonNames{si}));

                    % Col 2: Controlled charging (MW)
                    nexttile;
                    plot(avgCtrl{si}, 'LineWidth', 1.4);
                    grid on; box on; ylim(yl);
                    ylabel('Power (MW)'); xlabel('Hour of week (1–168)');
                    title(sprintf('%s — Controlled', seasonNames{si}));

                    % Col 3: Partial V2G composite (MW)
                    nexttile;
                    plot(avgV2G{si}, 'LineWidth', 1.6);
                    grid on; box on; ylim(yl);
                    ylabel('Power (MW)'); xlabel('Hour of week (1–168)');
                    title(sprintf('%s — Partial V2G (Vflex %d%%)', seasonNames{si}, sc));
                end

                sgtitle(tl, sprintf('%s | %s | Year %d | Vflex %d%%', ...
                        state, strrep(scenName,'_','\_'), Y, sc));

                outPng = fullfile(scenPathV2G, ...
                    sprintf('%sVflex_scaled_%d_compareOriginal_vsControlled_vsV2G_%d_seasons_avgweek.png', ...
                            v2gPrefix, sc, Y));
                exportgraphics(fig, outPng, 'Resolution', 150);
                close(fig);
                fprintf('Saved: %s\n', outPng);
            end
        end
    end
end

fprintf('\nAll done.\n');
end  % ===== main =====


% ======================= Helpers =======================

function fp = find_cc_csv(ccFolder, state, scenName)
% Find the coordinated-charging MW CSV for a given V2G scenario folder name.
% Returns fullpath or empty if not found.

    % Map V2G folder names -> reshapedCharging tokens (from your screenshot)
    map = containers.Map( ...
        {'3p1_solar_soak_evening_v2g', ...
         '3p2_peak_clipping', ...
         '3p3_pv_firming_ramp', ...
         '3p4_workplace_day_evening_discharge', ...
         '3p5_night_valley_morning_discharge', ...
         '3p6_near_optimal_flattening'}, ...
        {'solar_soak_evening_v2g', ...
         'peak_clipping', ...
         'pv_firming_ramp', ...
         'workplace_daytime', ...
         'night_valley_morning_support', ...
         'near_optimal_flattening'} );

    candidates = strings(0);

    % (a) mapped token (preferred)
    if isKey(map, scenName)
        token = map(scenName);
        candidates(end+1) = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_%s_MW.csv', state, token);
    end

    % (b) scenName without the "3p#_" prefix
    scenNo3p = regexprep(scenName, '^3p\\d+_', '');
    candidates(end+1) = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_%s_MW.csv', state, scenNo3p);

    % (c) scenName as-is (unlikely match but harmless to try)
    candidates(end+1) = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_%s_MW.csv', state, scenName);

    % Try exact filenames first
    for i = 1:numel(candidates)
        testfp = fullfile(ccFolder, candidates(i));
        if isfile(testfp)
            fp = testfp;
            return;
        end
    end

    % Fallback: wildcard search that contains the de-prefixed token
    wildcard = dir(fullfile(ccFolder, ...
        sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised*%s*_MW.csv', state, scenNo3p)));
    if ~isempty(wildcard)
        fp = fullfile(wildcard(1).folder, wildcard(1).name);
        return;
    end

    % Not found
    fp = '';
end

function T = read_table_ev(fp)
% Reader for MW tables: YEAR,MONTH,DAY + 24 hourly cols.
% Trims leading junk rows (NaN/<=0/non-integer date OR all-zero hour row).
    T = readtable(fp);
    if width(T) < 27
        error('Expected YEAR,MONTH,DAY + 24 hourly columns (>=27): %s', fp);
    end
    T.Properties.VariableNames(1:3) = {'YEAR','MONTH','DAY'};
    dataCols = 4:min(27, width(T));
    while height(T) >= 1
        y = T{1,1}; m = T{1,2}; d = T{1,3};
        badDate = any(isnan([y m d])) || any([y m d] <= 0) || any(abs([y m d] - round([y m d])) > 1e-9);
        rowHours = T{1, dataCols(1:24)};
        allZero  = all(rowHours == 0 | isnan(rowHours));
        if ~(badDate || allZero), break; end
        T(1,:) = [];
        fprintf('  [trim] Dropped leading junk row in: %s\n', fp);
    end
end

function [T1, T2] = align_by_date(Ta, Tb)
% Inner-join by YEAR,MONTH,DAY; keep shared days and same hour columns.
    hours1 = 4:min(27, width(Ta));
    hours2 = 4:min(27, width(Tb));
    hoursN = min(length(hours1), length(hours2));
    [~, ia, ib] = intersect(Ta{:,1:3}, Tb{:,1:3}, 'rows');
    T1 = Ta(ia, [1:3, 4:(3+hoursN)]);
    T2 = Tb(ib, [1:3, 4:(3+hoursN)]);
    T1.Properties.VariableNames(1:3) = {'YEAR','MONTH','DAY'};
    T2.Properties.VariableNames(1:3) = {'YEAR','MONTH','DAY'};
end

function avgWeeks = seasonal_avgweeks(T, targetYear, hourCols)
% Return 1x4 cell: {Summer, Autumn, Winter, Spring} each 168x1 double.
% Seasons (AU): Summer = Dec(Y-1) + Jan(Y) + Feb(Y), Autumn = Mar–May,
%               Winter = Jun–Aug, Spring = Sep–Nov.

    if nargin < 3, hourCols = 4:min(27, width(T)); end
    dt = datetime(T.YEAR, T.MONTH, T.DAY);
    H  = T{:, hourCols(1:24)};     % Nd x 24

    m_summer = ( (year(dt) == (targetYear-1) & month(dt) == 12) | ...
                 (year(dt) ==  targetYear   & (month(dt) == 1 | month(dt) == 2)) );
    m_autumn = (year(dt) == targetYear & ismember(month(dt), [3 4 5]));
    m_winter = (year(dt) == targetYear & ismember(month(dt), [6 7 8]));
    m_spring = (year(dt) == targetYear & ismember(month(dt), [9 10 11]));

    masks = {m_summer, m_autumn, m_winter, m_spring};
    avgWeeks = cell(1,4);

    for i = 1:4
        M = masks{i};
        if ~any(M)
            avgWeeks{i} = nan(168,1);
            continue;
        end

        dow = weekday(dt(M), 'monday');   % 1..7
        Hd  = H(M, :);                    % Nd x 24

        % Average by weekday; fill missing weekday with season mean
        W = nan(7, 24);
        seasonMean = mean(Hd, 1, 'omitnan');
        for d = 1:7
            sel = (dow == d);
            if any(sel)
                W(d, :) = mean(Hd(sel, :), 1, 'omitnan');
            else
                W(d, :) = seasonMean;
            end
        end
        avgWeeks{i} = reshape(W.', [], 1);  % 168x1
    end
end
