states = {'NSW','QLD','SA','TAS','VIC'};

% ISP years to report (calendar years, full Jan–Dec)
reportYears = [2024 2025 2030 2035 2040 2045 2050];

% Simulation windows (July–July)
simWindows = [2024 2029 2034 2039 2044 2049];  
windowNames = strcat("Y", string(simWindows), "_to_", string(simWindows+1));

% CSV header for 24-hr traces
correctHeader = 'Year,Month,Day,1,2,3,4,5,6,7,8,9,10,11,12,13,14,15,16,17,18,19,20,21,22,23,24';

% ---------- helper: compute per-year maxima ----------
computeMaxes = @(yearsVec, metaYMD, dataMat) local_compute_maxes(yearsVec, metaYMD, dataMat);
function outRow = local_compute_maxes(yearsVec, metaYMD, dataMat)
    allTimeMax = max(dataMat(:));
    perYear = nan(1, numel(yearsVec));
    for ii = 1:numel(yearsVec)
        y = yearsVec(ii);
        mask = (metaYMD(:,1) == y);
        if any(mask)
            perYear(ii) = max(dataMat(mask, :), [], 'all');
        else
            perYear(ii) = NaN;
        end
    end
    outRow = [allTimeMax, perYear];
end

% ---------- helper: max in a July–June window ----------
function p = maxInWindow(startYear, metaYMD, dataMat)
    mask = ( (metaYMD(:,1) == startYear & metaYMD(:,2) >= 7) | ...
             (metaYMD(:,1) == startYear+1 & metaYMD(:,2) <= 6) );
    if any(mask)
        p = max(dataMat(mask,:), [], 'all');
    else
        p = NaN;
    end
end

% ================================================================
% Collect results across all states
% ================================================================
allMaxRows = {};   % maxima rows
allScaleRows = {}; % scaling factor rows

for i = 1:length(states)
    state = states{i};

    % Build filenames
    file_opsopvlite = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_OPSO_MODELLING.csv', state);
    file_ev         = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EV.csv', state);
    file_evvpp      = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_EVVPP.csv', state);
    file_allEV_norm = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_allEV_normalised.csv', state);

    % Read tables
    T_opsopvlite = readtable(file_opsopvlite);
    T_ev         = readtable(file_ev);
    T_evvpp      = readtable(file_evvpp);
    T_allEV_norm = readtable(file_allEV_norm);

    % Metadata
    metaCols = T_opsopvlite{:,1:3};

    % ---------- Build allEV & withoutEV ----------
    allEV = T_ev{:,4:end} + T_evvpp{:,4:end};
    outFile_allEV = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_allEV.csv', state);
    fid = fopen(outFile_allEV,'w'); fprintf(fid, '%s\n', correctHeader); fclose(fid);
    dlmwrite(outFile_allEV, [metaCols allEV], '-append','delimiter',',','precision',12);

    withoutEV = T_opsopvlite{:,4:end} - allEV;
    outFile_withoutEV = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_withoutEV.csv', state);
    fid = fopen(outFile_withoutEV,'w'); fprintf(fid, '%s\n', correctHeader); fclose(fid);
    dlmwrite(outFile_withoutEV, [metaCols withoutEV], '-append','delimiter',',','precision',12);

    % ================================================================
    % Maxima (per year, per file type)
    % ================================================================
    max_OPSO   = computeMaxes(reportYears, metaCols, T_opsopvlite{:,4:end});
    max_EV     = computeMaxes(reportYears, metaCols, T_ev{:,4:end});
    max_EVVPP  = computeMaxes(reportYears, metaCols, T_evvpp{:,4:end});
    max_allEV  = computeMaxes(reportYears, metaCols, allEV);
    max_woEV   = computeMaxes(reportYears, metaCols, withoutEV);

    allMaxRows = [allMaxRows;
        [{[state '_OPSO_MODELLING']}, num2cell(max_OPSO)];
        [{[state '_EV']},             num2cell(max_EV)];
        [{[state '_EVVPP']},          num2cell(max_EVVPP)];
        [{[state '_allEV']},          num2cell(max_allEV)];
        [{[state '_withoutEV']},      num2cell(max_woEV)];
    ];
% ================================================================
% Scaling factors (per July–July window)
% % ================================================================
% allEV_norm = T_allEV_norm{:,4:end};
% P_all_max = max(allEV(:));   % global max of true allEV (MW)
% 
% F_vals = nan(1,numel(simWindows));
% for jj = 1:numel(simWindows)
%     % True MW peak in this window
%     peak_true = maxInWindow(simWindows(jj), metaCols, allEV);
% 
%     % Normalised peak in this window (already / P_all_max)
%     peak_norm = maxInWindow(simWindows(jj), metaCols, allEV_norm);
% 
%     % Correct scaling factor
%     % Multiply normalised trace (0–1) by this to recover MW for that window
%     if ~isnan(peak_true) && ~isnan(peak_norm) && peak_norm > 0
%         F_vals(jj) = peak_true / peak_norm;
%     else
%         F_vals(jj) = NaN;
%     end
% end
% 
% allScaleRows = [allScaleRows; [{state}, num2cell(F_vals)]];

% ================================================================
% Save combined outputs
% ================================================================
% 1) All maxima
hdrMax = [{'File','AllTime'}, arrayfun(@(y) sprintf('Y%d',y), reportYears, 'UniformOutput', false)];
maxTbl = cell2table(allMaxRows, 'VariableNames', hdrMax);
writetable(maxTbl, 'allStates_max_summary.csv');
fprintf('Wrote allStates_max_summary.csv\n');


