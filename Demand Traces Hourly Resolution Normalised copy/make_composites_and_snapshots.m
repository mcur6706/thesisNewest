function make_composites_and_snapshots()
% MAKE_COMPOSITES_AND_SNAPSHOTS  (allocation-scaled)
% Build EV composites (= Vmob + Vflex_scaled) for each state/scenario/scale,
% denormalise to MW using per-state Allocated(MW) factors, and export plots.
%
% Outputs written inside each scenario folder:
%   ..._Vflex_scaled_{X}_composite.csv                  (normalised; disable with MW_ONLY=true)
%   ..._Vflex_scaled_{X}_composite_MW.csv               (MW using allocMW(STATE))
%   ..._Vflex_scaled_{X}_composite_firstweek.png        (normalised; disable with MW_ONLY=true)
%   ..._Vflex_scaled_{X}_composite_MW_firstweek.png     (MW)
%   ..._Vflex_scaled_{X}_compareOriginal_vsComposite_firstweekSeasons.png  (MW)

clc;  root = pwd;

% === user knobs ===
scales         = [50 75 100];
MW_ONLY        = false;                 % set true to skip normalised CSVs/plots
seasonDefs     = struct('Summer',[12 1 2],'Autumn',[3 4 5],'Winter',[6 7 8],'Spring',[9 10 11]);

% === per-state Allocated(MW) factors (TOTAL = 172,000 MW) ===
allocMW = containers.Map( ...
  {'NSW','QLD','SA','TAS','VIC'}, ...
  [63925, 42986, 12070, 1416, 51603] );

% ------------------------------------------------------------
% Find all state-level partial-v2g folders
stateDirs = dir(fullfile(root, '*_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_partial_v2g'));
stateDirs = stateDirs([stateDirs.isdir]);
if isempty(stateDirs)
    error('No "*_EV_normalised_partial_v2g" state folders found under: %s', root);
end

for sd = 1:numel(stateDirs)
    statePath = fullfile(stateDirs(sd).folder, stateDirs(sd).name);

    % Parse STATE token, e.g., NSW
    tok = regexp(stateDirs(sd).name, '^([A-Z]{2,3})_RefYear_2023_', 'tokens', 'once');
    if isempty(tok)
        warning('Skip (cannot parse state) -> %s', stateDirs(sd).name);
        continue;
    end
    STATE = tok{1};

    if ~isKey(allocMW, STATE)
        warning('[%s] No Allocated(MW) factor provided; skipping.', STATE);
        continue;
    end
    stateAllocMW = allocMW(STATE);
    fprintf('\n[%s] Using Allocated(MW) = %.6g (replaces rawMaxMW scaling)\n', STATE, stateAllocMW);

    % Load "Original" EV trace in MW for comparison plots
    rawEVfile = fullfile(root, sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV.csv', STATE));
    if ~isfile(rawEVfile)
        warning('[%s] Missing raw EV (MW) file for comparison: %s', STATE, rawEVfile);
        Traw = table();  % empty sentinel -> skip seasonal plot
    else
        Traw = read_ev_table_MW(rawEVfile);
    end

    % ---- iterate scenario folders (3p1_*, 3p2_*, ...) ----
    scenDirs = dir(fullfile(statePath, '3p*'));
    scenDirs = scenDirs([scenDirs.isdir]);
    if isempty(scenDirs)
        warning('No scenario folders under: %s', statePath);
        continue;
    end

    for k = 1:numel(scenDirs)
        scenName = scenDirs(k).name;
        scenPath = fullfile(scenDirs(k).folder, scenName);

        basePrefix   = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV_normalised_%s_', STATE, scenName);
        mobilityFile = fullfile(scenPath, [basePrefix 'mobility_full.csv']);
        if ~isfile(mobilityFile)
            warning('[%s|%s] Missing mobility file: %s', STATE, scenName, mobilityFile);
            continue;
        end

        % read mobility once (normalised)
        Tmob = read_ev_table_norm(mobilityFile);
        dataCols = 4:min(27, width(Tmob));

        for sc = scales
            vflexFile = fullfile(scenPath, sprintf('%sVflex_scaled_%d.csv', basePrefix, sc));
            if ~isfile(vflexFile)
                warning('[%s|%s] Missing Vflex file: %s', STATE, scenName, vflexFile);
                continue;
            end
            Tvf = read_ev_table_norm(vflexFile);

            % shape check
            if ~isequal(size(Tmob), size(Tvf))
                warning('[%s|%s] Size mismatch (Vmob vs Vflex_%d). Skipping.', STATE, scenName, sc);
                continue;
            end

            % ---- build composite (normalised) ----
            Tcomp = Tmob;
            Tcomp{:, dataCols(1:24)} = Tmob{:, dataCols(1:24)} + Tvf{:, dataCols(1:24)};

            % (optional) save normalised + first-week plot
            if ~MW_ONLY
                compCsv = fullfile(scenPath, sprintf('%sVflex_scaled_%d_composite.csv', basePrefix, sc));
                writetable(Tcomp, compCsv);
                fprintf('  -> %s\n', compCsv);

                wMob = firstweek_vector(Tmob);
                wVf  = firstweek_vector(Tvf);
                wCmp = firstweek_vector(Tcomp);

                fig = figure('Visible','off');
                plot(wMob, 'LineWidth', 1.2); hold on;
                plot(wVf,  'LineWidth', 1.2);
                plot(wCmp, 'LineWidth', 1.8);
                grid on; box on;
                xlabel('Hour of first week (1–168)');
                ylabel('EV fleet power (normalised, +charge / –discharge)');
                ylim([-0.01 0.01]); yticks(-0.01:0.005:0.01);
                title(sprintf('%s | %s | Vflex %d%% (normalised)', STATE, strrep(scenName,'_','\_'), sc));
                legend({'Mobility','Vflex (scaled)','Composite'}, 'Location','best');
                pngOut = fullfile(scenPath, sprintf('%sVflex_scaled_%d_composite_firstweek.png', basePrefix, sc));
                exportgraphics(fig, pngOut, 'Resolution', 150);
                close(fig);
                fprintf('  -> %s\n', pngOut);
            end

            % ---- denormalise to MW using Allocated(MW) ----
            Tcomp_MW = Tcomp;
            Tcomp_MW{:, dataCols(1:24)} = Tcomp{:, dataCols(1:24)} * stateAllocMW;

            compCsvMW = fullfile(scenPath, sprintf('%sVflex_scaled_%d_composite_MW.csv', basePrefix, sc));
            writetable(Tcomp_MW, compCsvMW);
            fprintf('  -> %s\n', compCsvMW);

            % first week MW plot
            wCmpMW = firstweek_vector(Tcomp_MW);
            fig2 = figure('Visible','off');
            plot(wCmpMW, 'LineWidth', 1.8); grid on; box on;
            xlabel('Hour of first week (1–168)');
            ylabel('Power (MW)');
            title(sprintf('%s | %s | Vflex %d%% (composite in MW)', STATE, strrep(scenName,'_','\_'), sc));
            pngOutMW = fullfile(scenPath, sprintf('%sVflex_scaled_%d_composite_MW_firstweek.png', basePrefix, sc));
            exportgraphics(fig2, pngOutMW, 'Resolution', 150);
            close(fig2);
            fprintf('  -> %s\n', pngOutMW);

            % ---- seasonal first-week comparison: Original (MW) vs Composite (MW) ----
            try
                if ~isempty(Traw)
                    fig3 = figure('Visible','off');  tiledlayout(2,2,'TileSpacing','compact','Padding','compact');
                    seasonNames = fieldnames(seasonDefs);
                    for si = 1:numel(seasonNames)
                        nexttile;
                        months = seasonDefs.(seasonNames{si});

                        wOrig = firstweek_by_season(Traw, months);       % MW
                        wComp = firstweek_by_season(Tcomp_MW, months);   % MW

                        plot(wOrig, 'LineWidth', 1.2); hold on;
                        plot(wComp, 'LineWidth', 1.8);
                        grid on; box on;
                        title(seasonNames{si});
                        xlabel('Hour of first week (1–168)');
                        ylabel('MW');
                        legend({'Original EV (MW)','Composite (MW)'}, 'Location','best');
                    end
                    sgtitle(sprintf('%s | %s | Vflex %d%% | Seasonal first weeks', ...
                        STATE, strrep(scenName,'_','\_'), sc));

                    pngSeasons = fullfile(scenPath, ...
                        sprintf('%sVflex_scaled_%d_compareOriginal_vsComposite_firstweekSeasons.png', ...
                                basePrefix, sc));
                    exportgraphics(fig3, pngSeasons, 'Resolution', 150);
                    close(fig3);
                    fprintf('  -> %s\n', pngSeasons);
                else
                    warning('  [%s|%s] Seasonal comparison skipped (no raw EV MW file).', STATE, scenName);
                end
            catch ME
                warning('  [seasonal plot skipped] %s', ME.message);
            end
        end
    end
end

fprintf('\nAll done.\n');
end

% ======================= Helpers =======================

function T = read_ev_table_MW(fp)
% Read YEAR,MONTH,DAY + 24 hourly columns in MW; trim obvious bad rows.
    T = readtable(fp);
    if width(T) < 27
        error('Expected YEAR,MONTH,DAY + 24 hours (>=27 cols): %s', fp);
    end
    T.Properties.VariableNames(1:3) = {'YEAR','MONTH','DAY'};
    dataCols = 4:min(27, width(T));
    while height(T) >= 1
        y = T{1,1}; m = T{1,2}; d = T{1,3};
        badDate = any(isnan([y m d])) || any([y m d] <= 0) ...
               || any(abs([y m d] - round([y m d])) > 1e-9);
        row = T{1, dataCols(1:24)};
        allZero = all(row == 0 | isnan(row));
        if ~(badDate || allZero), break; end
        T(1,:) = []; fprintf('  [trim] Dropped leading junk row in: %s\n', fp);
    end
end

function T = read_ev_table_norm(fp)
% Read normalised YEAR,MONTH,DAY + 24 hourly columns; trim out-of-range/junk rows.
    T = readtable(fp);
    if width(T) < 27
        error('Expected YEAR,MONTH,DAY + 24 hours (>=27 cols): %s', fp);
    end
    T.Properties.VariableNames(1:3) = {'YEAR','MONTH','DAY'};
    dataCols = 4:min(27, width(T));
    while height(T) >= 1
        y = T{1,1}; m = T{1,2}; d = T{1,3};
        badDate  = any(isnan([y m d])) || any([y m d] <= 0) ...
                || any(abs([y m d] - round([y m d])) > 1e-9);
        row      = T{1, dataCols(1:24)};
        allZero  = all(row == 0 | isnan(row));
        outRange = max(abs(row), [], 'all', 'omitnan') > 1;
        if ~(badDate || allZero || outRange), break; end
        T(1,:) = []; fprintf('  [trim] Dropped leading junk row in: %s\n', fp);
    end
end

function w = firstweek_vector(T)
% Flatten first 7 days × 24 hours into a 168×1 vector.
    dataCols = 4:min(27, width(T));
    if height(T) < 7 || numel(dataCols) < 24
        error('Need at least 7 rows and 24 hourly columns.');
    end
    block = T{1:7, dataCols(1:24)};   % 7x24
    w = reshape(block.', [], 1);      % 168×1
end

function w = firstweek_by_season(T, monthsWanted)
% Return first 168 h within the first contiguous week whose MONTH is in monthsWanted.
    dataCols = 4:min(27, width(T));
    mon = T{:,2};
    idx = find(ismember(mon, monthsWanted));
    if numel(idx) < 7
        error('Not enough rows found for months %s.', mat2str(monthsWanted));
    end
    idx = idx(1:7);
    block = T{idx, dataCols(1:24)};   % 7x24
    w = reshape(block.', [], 1);      % 168x1
end
