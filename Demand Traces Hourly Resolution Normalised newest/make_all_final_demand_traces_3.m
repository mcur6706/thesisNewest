%% make_all_final_demand_traces_3.m
% FINAL demand traces (with-EV) for:
%   - Uncontrolled: copy PVLITE → {STATE}_uncontrolled_finalDemand_MW.csv
%   - Group 2 (charging-only):  base + EV → {STATE}_{scenario_name}_controlled_demand_MW_final.csv
%       where scenario_name ∈ {2p1_solar_soak, 2p2_peak_clipping, 2p3_pv_firming_ramp,
%                              2p4_workplace_day, 2p5_night_valley, 2p6_near_optimal_flatten}
%   - Group 3 (partial V2G):    base + EV → {STATE}_{scenario}_Vflex_scaled_{availability}_demand_MW_final.csv
%       where scenario ∈ {3p1_solar_soak_evening_v2g, 3p2_peak_clipping, 3p3_pv_firming_ramp,
%                         3p4_workplace_day_evening_discharge, 3p5_night_valley_morning_discharge,
%                         3p6_near_optimal_flattening}
%
% Run from your "main" directory.

clc; clear; close all;

root   = pwd;
outDir = fullfile(root, 'final demand traces 3');
if ~exist(outDir, 'dir'), mkdir(outDir); end

% ---- Discover states from Group 2/3 folders ----
g2_dirs = dir('*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_reshapedCharging');
g3_dirs = dir('*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_partial_v2g');

states = string.empty(0,1);
for k=1:numel(g2_dirs)
    if g2_dirs(k).isdir
        nm = g2_dirs(k).name;
        states(end+1) = string(extractBefore(nm, '_RefYear')); %#ok<SAGROW>
    end
end
for k=1:numel(g3_dirs)
    if g3_dirs(k).isdir
        nm = g3_dirs(k).name;
        states(end+1) = string(extractBefore(nm, '_RefYear')); %#ok<SAGROW>
    end
end
states = unique(states);
if isempty(states)
    error('No state folders found. Run from your main directory.');
end

fprintf('States detected: %s\n', strjoin(states, ', '));

% ===================== MAIN LOOP =====================
for s = 1:numel(states)
    STATE = states(s);
    fprintf('\n#################### STATE: %s ####################\n', STATE);

    % ---- Base (withoutEV) and PVLITE (uncontrolled) ----
    basePath   = find_first_file(sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_withoutEV*.csv', STATE));
    pvlitePath = find_first_file(sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_OPSO_MODELLING_PVLITE*.csv', STATE));

    if isempty(basePath)
        warning('Missing %s ...withoutEV*.csv. Skipping state %s.', STATE, STATE);
        continue;
    end

    % ---- Uncontrolled: copy PVLITE ----
    if ~isempty(pvlitePath)
        out_uncontrolled = fullfile(outDir, sprintf('%s_uncontrolled_finalDemand_MW.csv', STATE));
        try
            copyfile(pvlitePath, out_uncontrolled);
            % Normalize header
            Tfix = read_daily_csv_strict(out_uncontrolled);
            writetable(Tfix, out_uncontrolled);
            fprintf('  -> wrote %s\n', out_uncontrolled);
        catch ME
            warning('Could not copy PVLITE for %s: %s', STATE, ME.message);
        end
    else
        warning('Missing %s ...OPSO_MODELLING_PVLITE*.csv. Uncontrolled copy will be skipped.', STATE);
    end

    % ---- Load base once ----
    Tbase = read_daily_csv_strict(basePath);

    % ================= GROUP 2 (charging-only) =================
    g2_state_dir = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_reshapedCharging', STATE);
    if exist(g2_state_dir, 'dir')
        EVg2 = dir(fullfile(g2_state_dir, sprintf('%s_2p*_charging_only_MW_final*.csv', STATE)));
        for i = 1:numel(EVg2)
            inEV = fullfile(EVg2(i).folder, EVg2(i).name);
            Tev  = read_daily_csv_strict(inEV);

            Tout = add_ev_to_base(Tbase, Tev);

            % INPUT e.g.:  NSW_2p2_peak_clipping_charging_only_MW_final.csv
            % OUTPUT:      NSW_2p2_peak_clipping_controlled_demand_MW_final.csv
            scenStem = regexprep(EVg2(i).name, '\.csv$', '');
            scenStem = regexprep(scenStem, '^([A-Z]{2,3}_)', '');                   % drop "STATE_"
            scenStem = regexprep(scenStem, '_charging_only_MW_final$', '');         % drop tail
            outName  = sprintf('%s_%s_controlled_demand_MW_final.csv', STATE, scenStem);

            outPath = fullfile(outDir, outName);
            writetable(Tout, outPath);
            fprintf('  -> wrote %s\n', outName);
        end
    else
        fprintf('  (no Group 2 folder for %s)\n', STATE);
    end

    % ================= GROUP 3 (partial V2G) =================
    g3_state_dir = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_partial_v2g', STATE);
    if exist(g3_state_dir, 'dir')
        % scenario directory names are the EXACT scenario strings you want:
        %   3p1_solar_soak_evening_v2g
        %   3p2_peak_clipping
        %   3p3_pv_firming_ramp
        %   3p4_workplace_day_evening_discharge
        %   3p5_night_valley_morning_discharge
        %   3p6_near_optimal_flattening
        scenDirs = dir(fullfile(g3_state_dir, '3p*'));
        for d = 1:numel(scenDirs)
            if ~scenDirs(d).isdir, continue; end
            scenario_name = string(scenDirs(d).name);   % <-- use folder name exactly
            sd = fullfile(scenDirs(d).folder, scenDirs(d).name);

            % Look for EV files inside scenario folder
            EVg3 = dir(fullfile(sd, sprintf('%s_3p*_*.csv', STATE)));
            for i = 1:numel(EVg3)
                inEV = fullfile(EVg3(i).folder, EVg3(i).name);
                Tev  = read_daily_csv_strict(inEV);

                Tout = add_ev_to_base(Tbase, Tev);

                % Parse availability. Prefer "_Vflex_scaled_(\d+)" pattern; fallback to trailing _(\d+)
                fnameNoExt = regexprep(EVg3(i).name, '\.csv$', '');
                avail = regexp(fnameNoExt, '_Vflex_scaled_(\d+)', 'tokens', 'once');
                if ~isempty(avail)
                    availability = avail{1};
                else
                    avail2 = regexp(fnameNoExt, '_([0-9]{2,3})$', 'tokens', 'once');
                    if ~isempty(avail2)
                        availability = avail2{1};
                    else
                        warning('Could not parse availability from "%s"; defaulting to "100".', EVg3(i).name);
                        availability = '100';
                    end
                end

                % Build EXACT requested name:
                % {STATE}_{scenario}_Vflex_scaled_{availability}_demand_MW_final.csv
                outName = sprintf('%s_%s_Vflex_scaled_%s_demand_MW_final.csv', STATE, scenario_name, availability);

                outPath = fullfile(outDir, outName);
                writetable(Tout, outPath);
                fprintf('  -> wrote %s\n', outName);
            end
        end
    else
        fprintf('  (no Group 3 folder for %s)\n', STATE);
    end
end

fprintf('\nAll states done. Results in: %s\n', outDir);

% ===================== HELPERS =====================

function pathOut = find_first_file(pattern)
% First file in current folder; if none, search recursively in subfolders.
    d = dir(pattern);
    if ~isempty(d)
        pathOut = fullfile(d(1).folder, d(1).name);
        return;
    end
    d = dir(fullfile('**', pattern));
    if ~isempty(d)
        pathOut = fullfile(d(1).folder, d(1).name);
    else
        pathOut = '';
    end
end

function T = read_daily_csv_strict(path)
% Enforce clean daily-wide format:
%   Year,Month,Day,1,2,...,24  (27 columns)
% Drop a junk 2nd row if present.
    if ~exist(path, 'file')
        error('File not found: %s', path);
    end
    opts = detectImportOptions(path, 'NumHeaderLines', 0);
    T = readtable(path, opts);

    % Drop junk second row if looks like Var* artifacts or non-numeric hours
    if height(T) >= 2
        row2 = string(T{2,:});
        if any(contains(row2, "Var", 'IgnoreCase', true))
            T(2,:) = [];
        end
    end

    if width(T) < 27
        error('File %s must have at least 27 columns (Year,Month,Day,1..24).', path);
    end

    T.Properties.VariableNames(1:27) = [{'Year','Month','Day'}, arrayfun(@num2str, 1:24, 'UniformOutput', false)];

    for k = 4:27
        if ~isnumeric(T{:,k})
            T{:,k} = str2double(string(T{:,k}));
        end
    end

    % Drop completely empty date rows if any
    bad = isnan(T.Year) | isnan(T.Month) | isnan(T.Day);
    T(bad, :) = [];
end

function Tout = add_ev_to_base(Tbase, Tev)
% Inner-join on (Year,Month,Day) and sum hours 1..24.
    keyB = Tbase(:,1:3);
    keyE = Tev(:,1:3);

    kb = strcat(string(keyB.Year), "-", string(keyB.Month), "-", string(keyB.Day));
    ke = strcat(string(keyE.Year), "-", string(keyE.Month), "-", string(keyE.Day));

    [~, ia, ie] = intersect(kb, ke, 'stable');
    if isempty(ia)
        error('Base and EV files have no overlapping (Year,Month,Day).');
    end

    B = Tbase(ia, :);
    E = Tev(ie, :);

    S = B; % copy & overwrite hour columns
    for h = 1:24
        col = 3 + h; % 4..27
        S{:, col} = B{:, col} + E{:, col};
    end

    Tout = S;
end
