%% NORMALISER — rebuild allEV (=EV) and withoutEV (overwrite), then summarise maxima

states = {'NSW','QLD','SA','TAS','VIC'};

% fixed header (24 hourly columns; change to 48 if needed)
correctHeader = 'Year,Month,Day,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24';

% summary struct (per state)
S = struct('state',[],'maxOPSOPVLITE',[],'maxEV',[],'maxAllEV',[],'maxWithoutEV',[]);
S(numel(states)) = S;  % preallocate

for i = 1:numel(states)
    st = states{i};

    % Source files (must exist)
    fOPSO = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_OPSO_MODELLING_PVLITE.csv', st);
    fEV   = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV.csv', st);

    assert(exist(fOPSO,'file')==2, ['Missing file: ' fOPSO]);
    assert(exist(fEV,'file')==2,   ['Missing file: ' fEV]);

    % Read
    T_opso = readtable(fOPSO);
    T_ev   = readtable(fEV);

    % Split meta and values
    meta = T_opso{:,1:3};     % Year, Month, Day
    Vop  = T_opso{:,4:end};
    Vev  = T_ev{:,4:end};

    % Rebuild series
    VallEV = Vev;             % allEV = EV
    VwoEV  = Vop - Vev;       % withoutEV = OPSO - EV
    VwoEV  = max(VwoEV, 0);   % clamp negatives

    % Output files (always overwrite)
    fAllEV = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_allEV.csv', st);
    fWoEV  = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_withoutEV.csv', st);

    write_clean_csv(fAllEV, correctHeader, meta, VallEV);  % overwrite
    write_clean_csv(fWoEV,  correctHeader, meta, VwoEV);   % overwrite

    % Collect maxima
    S(i).state        = st;
    S(i).maxOPSO      = max(Vop(:));
    S(i).maxEV        = max(Vev(:));
    S(i).maxAllEV     = max(VallEV(:));
    S(i).maxWithoutEV = max(VwoEV(:));

    fprintf('[%s] Max OPSO=%.2f  EV=%.2f  allEV=%.2f  withoutEV=%.2f\n', ...
        st, S(i).maxOPSO, S(i).maxEV, S(i).maxAllEV, S(i).maxWithoutEV);
end

% Write/overwrite summary
Summary = table( string({S.state})', [S.maxOPSO]', [S.maxEV]', ...
                 [S.maxAllEV]', [S.maxWithoutEV]', ...
    'VariableNames', {'State','Max_OPSOPVLITE','Max_EV','Max_allEV','Max_withoutEV'});
writetable(Summary, 'max_values_summary.csv');
disp('Saved: max_values_summary.csv');

%% ------------------------------------------------------------
%% PART 2 — Compute Max & Annual Sum for allEV files (per ISP window)
%% ------------------------------------------------------------

windows = [2025 2030 2035 2040 2045 2050];  % starting years
windowNames = strcat("Y", string(windows), "_to_", string(windows+1));

AllEVSummary = [];

for i = 1:numel(states)
    st = states{i};
    fAllEV = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_allEV.csv', st);
    assert(exist(fAllEV,'file')==2, ['Missing file: ' fAllEV]);

    T = readtable(fAllEV);

    % Year, Month, Day are always first three columns
    years  = T{:,1};
    months = T{:,2};
    days   = T{:,3};
    vals   = T{:,4:end};

    slotsPerDay = size(vals,2);
    slotHours = 24 / slotsPerDay;  % =1 if 24 columns, =0.5 if 48 columns

    % Build datetime for each day
    timeVec = datetime(years, months, days);

    for w = 1:numel(windows)
        y1 = windows(w); y2 = y1 + 1;
        startDate = datetime(y1,7,1);
        endDate   = datetime(y2,6,30);

        mask = timeVec >= startDate & timeVec <= endDate;
        if ~any(mask)
            AllEVSummary = [AllEVSummary; {st, windowNames(w), NaN, NaN}];
            fprintf('[%s - %s] No rows found in this window.\n', st, windowNames(w));
            continue;
        end

        subVals = vals(mask,:);
        hourlyVals = reshape(subVals.',[],1);

        % === Metrics ===
        maxMW   = max(hourlyVals, [], 'omitnan');              % 1. Max MW
        totalMWh = sum(hourlyVals, 'omitnan') * slotHours;     % 2. Sum MWh

        AllEVSummary = [AllEVSummary; {st, windowNames(w), maxMW, totalMWh}];
        fprintf('[%s - %s] Max=%.2f MW  Sum=%.0f MWh\n', st, windowNames(w), maxMW, totalMWh);
    end
end

AllEVSummaryTbl = cell2table(AllEVSummary, ...
    'VariableNames', {'State','Window','Max_MW','Sum_MWh'});
writetable(AllEVSummaryTbl, 'max_allEV_summary.csv');
disp('Saved: max_allEV_summary.csv');

%% --------- helper (overwrites file) ----------
function write_clean_csv(outfile, header, meta, data)
    % meta: Nx3 [Year Month Day], data: Nx24 (or Nx48)
    T = [array2table(meta, 'VariableNames', {'Year','Month','Day'}), array2table(data)];
    writetable(T, outfile);
    % reopen to enforce exact header and strip artefact rows
    fid = fopen(outfile,'r');
    L = textscan(fid,'%s','Delimiter','\n'); fclose(fid);
    L = L{1};
    if isempty(L), return; end
    L{1} = header;
    fid = fopen(outfile,'w');
    for k = 1:numel(L), fprintf(fid,'%s\n',L{k}); end
    fclose(fid);
    fprintf('Overwrote %s\n', outfile);
end
