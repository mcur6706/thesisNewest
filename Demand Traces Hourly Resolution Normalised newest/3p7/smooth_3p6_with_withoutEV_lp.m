%% smooth_3p6_weekly_tile_lp.m
% Optimise ONE weekly EV composite (168h) per year via LP, then tile across the year.
% Peak-min objective with weekly energy tolerance and ramp limits.
% Works for both avail=100 and avail=75 if files exist.

clc; clear; close all;

% --------------------------- USER KNOBS ---------------------------
Gamma        = 0.05;    % ramp slack weight in objective
RampFrac     = 0.30;    % max |ΔV| per hour as fraction of weekly envelope (start lenient)
HeadroomFrac = 0.05;    % ±5% envelope headroom for per-hour power bounds
TolWeekly    = 0.05;    % ±5% weekly EV-energy tolerance inside LP
DoPlots      = true;    % save first-week compare PNGs per year/availability
TargetMonth  = 7;       % pick the representative week from this month (7 = July)
% ------------------------------------------------------------------

% Find states by withoutEV files
woList = dir('*_RefYear_2023_STEP_CHANGE_POE10_withoutEV*.csv');
if isempty(woList)
    error('No "*_RefYear_2023_STEP_CHANGE_POE10_withoutEV*.csv" in %s', pwd);
end

for i = 1:numel(woList)
    f_wo  = fullfile(woList(i).folder, woList(i).name);
    STATE = extractBefore(woList(i).name, '_RefYear');
    if isempty(STATE), continue; end

    fprintf('\n==================== STATE: %s ====================\n', STATE);

    f_allEV   = sprintf('%s_RefYear_2023_STEP_CHANGE_POE10_allEV.csv', STATE);
    f_3p6_100 = sprintf('%s_3p6_near_optimal_flattening_controlled_demand_MW_final_100.csv', STATE);
    f_3p6_075 = sprintf('%s_3p6_near_optimal_flattening_controlled_demand_MW_final_75.csv',  STATE);

    if ~exist(f_allEV,'file')
        warning('Missing %s. Skipping %s.', f_allEV, STATE);
        continue;
    end
    if ~exist(f_3p6_100,'file') && ~exist(f_3p6_075,'file')
        warning('No 3p6 composite for %s (neither 100 nor 75). Skipping.', STATE);
        continue;
    end

    % --- Load & clean base series (delete 2nd row, normalise header) ---
    T_wo    = read_dailywide_any(f_wo,    true,  true);
    T_allEV = read_dailywide_any(f_allEV, true,  true);

    TT_wo    = dailyWide_to_hourlyTT(T_wo,    'MW');   % without EVs
    TT_allEV = dailyWide_to_hourlyTT(T_allEV, 'MW');   % uncontrolled EV

    % Candidate availability composites
    availFiles = { f_3p6_100, '100';  f_3p6_075, '75' };
    for a = 1:size(availFiles,1)
        f_comp = availFiles{a,1};  avail = availFiles{a,2};
        if ~exist(f_comp,'file')
            fprintf('  [avail=%s] Missing composite: %s (skip)\n', avail, f_comp);
            continue;
        end
        fprintf('  [avail=%s] Processing: %s\n', avail, f_comp);

        % Composite is already clean, but force header normalisation (safe)
        T_comp  = read_dailywide_any(f_comp, false, true);
        TT_comp = dailyWide_to_hourlyTT(T_comp, 'MW');

        % Align all to common hourly axis
        [TTc, TTw] = align_intersection(TT_comp, TT_wo);
        [TTc, TTe] = align_intersection(TTc, TT_allEV);
        t      = TTc.Time;
        Vcomp  = TTc.MW;     % current EV composite (Vmob + Vflex)
        L_woEV = TTw.MW;     % demand without EVs
        EVu    = TTe.MW;     % uncontrolled EV

        Yall   = year(t);
        years  = unique(Yall).';

        % Output container for the whole multi-year span
        V_new_all = nan(size(Vcomp));

        for yy = years
            % -------- pick a clean 168h week from TargetMonth (default July) --------
            idxWeek = pick_one_clean_week(t, yy, TargetMonth);
            if ~any(idxWeek)
                warning('  [Y=%d avail=%s] No clean 168h week found in month=%d. Skipping year.', yy, avail, TargetMonth);
                continue;
            end

            % Weekly slices
            tw = t(idxWeek);
            Lw = L_woEV(idxWeek);
            Vw = Vcomp(idxWeek);
            Uw = EVu(idxWeek); %#ok<NASGU> % (not needed inside weekly LP; used in annual rescale later)

            % --- Per-hour envelope bounds with small headroom ---
            absEnv = max(abs(Vw), 1e-6);
            Pmax_w = (1+HeadroomFrac) * absEnv;
            Pmin_w = -(1+HeadroomFrac) * absEnv;

            % Ramp limit (scalar) and objective weight
            Rmax_w = RampFrac * max(absEnv);

            % --- Solve weekly LP (sparse; weekly energy tolerance only) ---
            [Vw_new, ~, ~] = improve_composite_peakmin_lp_weekly( ...
                tw, Lw, Vw, Pmin_w, Pmax_w, Rmax_w, Gamma, TolWeekly, true);

            % -------- tile across year & micro-rescale to 70% annual target --------
            idxYearAll = (Yall == yy);
            Nyear      = sum(idxYearAll);
            reps       = ceil(Nyear / 168);
            Vyear_tiled = repmat(Vw_new(:), reps, 1);
            Vyear_tiled = Vyear_tiled(1:Nyear);

            Ey_u   = sum(EVu(idxYearAll));     % uncontrolled EV energy (MW·h)
            Ey_til = sum(Vyear_tiled);
            if Ey_til ~= 0
                s = (0.70 * Ey_u) / Ey_til;   % 70% reservation
                Vyear_final = s * Vyear_tiled;
            else
                Vyear_final = Vyear_tiled;
            end

            % Stick back into full vector
            V_new_all(idxYearAll) = Vyear_final;

            % First-week comparison plot (optional)
            if DoPlots
                idxShow = find(idxYearAll, 1, 'first') + (0:min(167, Nyear-1));
                f = figure('Color','w','Visible','off');
                plot(t(idxShow), L_woEV(idxShow) + Vcomp(idxShow), 'LineWidth',1.2); hold on;
                plot(t(idxShow), L_woEV(idxShow) + V_new_all(idxShow), 'LineWidth',1.8);
                grid on; ylabel('MW');
                legend('Before (woEV+3p6)', 'After LP (tiled)', 'Location','best');
                title(sprintf('%s %d avail=%s | first-week peak %.0f→%.0f MW', ...
                    STATE, yy, avail, ...
                    max(L_woEV(idxShow)+Vcomp(idxShow)), max(L_woEV(idxShow)+V_new_all(idxShow))));
                png = sprintf('%s_3p6_avail%s_%d_firstWeek_compare.png', STATE, avail, yy);
                exportgraphics(f, png, 'Resolution',150); close(f);
                fprintf('    [Y=%d avail=%s] Plot: %s\n', yy, avail, png);
            end
        end

        % --- Write whole-span CSV (daily wide) ---
        outCsv = sprintf('%s_3p6_near_optimal_flattening_controlled_demand_MW_final_%s_TILED_LP.csv', STATE, avail);
        write_hourly_to_daily_csv(t, V_new_all, outCsv);
        fprintf('  [avail=%s] Wrote: %s\n', avail, outCsv);
    end
end

fprintf('\nAll done.\n');

% ============================= HELPERS =============================

function T = read_dailywide_any(fname, deleteSecondRow, forceHeader27)
    % Robust reader: optionally delete 2nd row; force first 27 headers to
    % Year,Month,Day,1..24; numericise columns 4..27.
    opts = detectImportOptions(fname, 'NumHeaderLines', 0);
    T = readtable(fname, opts);
    if deleteSecondRow && height(T) >= 2
        T(2,:) = [];
    end
    if forceHeader27
        ncols = width(T);
        if ncols < 27
            error('File %s has only %d columns; need at least 27 (Year,Month,Day,1..24).', fname, ncols);
        end
        newNames = [{'Year','Month','Day'}, arrayfun(@num2str, 1:24, 'UniformOutput', false)];
        T.Properties.VariableNames(1:27) = newNames;
    else
        must = {'Year','Month','Day'};
        if any(~ismember(must, T.Properties.VariableNames(1:min(27,width(T)))))
            newNames = [{'Year','Month','Day'}, arrayfun(@num2str, 1:24, 'UniformOutput', false)];
            T.Properties.VariableNames(1:27) = newNames;
        end
    end
    for k = 4:27
        if ~isnumeric(T{:,k}), T{:,k} = str2double(string(T{:,k})); end
    end
end

function TT = dailyWide_to_hourlyTT(T, varname)
    % Convert daily-wide table (Year,Month,Day,1..24) to hourly timetable.
    Y=T.Year; M=T.Month; D=T.Day; nDays=height(T);
    t  = NaT(nDays*24,1);
    y  = zeros(nDays*24,1);
    p=1;
    for i=1:nDays
        base = datetime(Y(i),M(i),D(i),0,0,0);
        hrs  = (0:23)';
        ti   = base + hours(hrs);
        vi   = T{i,4:27}.';
        t(p:p+23) = ti;  y(p:p+23) = vi;  p = p + 24;
    end
    TT = timetable(t, y, 'VariableNames', {varname});
    bad = isnat(TT.t) | isnan(TT.(varname));
    if any(bad), TT(bad,:) = []; end
    TT = sortrows(TT);
    TT.Properties.DimensionNames = {'Time','Vars'};
end

function [TTa, TTb] = align_intersection(TTa, TTb)
    % Align two timetables on the intersection of timestamps.
    t_common = intersect(TTa.Time, TTb.Time);
    TTa = sortrows(TTa(ismember(TTa.Time, t_common), :));
    TTb = sortrows(TTb(ismember(TTb.Time, t_common), :));
end

function idxWeek = pick_one_clean_week(t, yearVal, monthVal)
    % Return a logical index of exactly 168 consecutive hourly samples
    % from the first full 7-day window inside the given month/year.
    idxWeek = false(size(t));
    idxYM = (year(t)==yearVal) & (month(t)==monthVal);
    if ~any(idxYM), return; end
    tt = t(idxYM);
    basePos = find(idxYM);
    dlist = unique(day(tt), 'stable');
    for k = 1:numel(dlist)-6
        daysWin = dlist(k:k+6);
        localMask = ismember(day(tt), daysWin);
        pos = basePos(localMask);
        if numel(pos) >= 168
            % ensure strictly consecutive hours
            pos = pos(1) + (0:167);
            if pos(end) <= numel(t) && all(hours(diff(t(pos)))==1)
                idxWeek(pos) = true;
                return;
            end
        end
    end
    % fallback: try the first strictly consecutive 168h block of the year
    idxY = (year(t)==yearVal);
    posY = find(idxY);
    for start = 1:(numel(posY)-168)
        pos = posY(start) + (0:167);
        if pos(end) <= numel(t) && all(hours(diff(t(pos)))==1)
            idxWeek(pos) = true;
            return;
        end
    end
end

function write_hourly_to_daily_csv(t, yMW, outPath)
    Y=year(t); M=month(t); D=day(t); H=hour(t);
    T=table(Y,M,D,H,yMW,'VariableNames',{'Year','Month','Day','Hour','MW'});
    days=unique(T(:,1:3));
    out=[days, array2table(nan(height(days),24), 'VariableNames', arrayfun(@num2str,1:24,'UniformOutput',false))];
    for i=1:height(days)
        idx=(T.Year==days.Year(i) & T.Month==days.Month(i) & T.Day==days.Day(i));
        hv=T.Hour(idx); mv=T.MW(idx);
        for h=0:23
            j=find(hv==h,1,'first');
            if ~isempty(j), out{i,3+h+1}=mv(j); end
        end
    end
    writetable(out, outPath);
end

function [Vw_new, d_opt, t_peak] = improve_composite_peakmin_lp_weekly( ...
        tw, Lw, Vw, Pmin_w, Pmax_w, Rmax_w, Gamma, tol_rel, autoRelaxRamp)
% Weekly (168h) LP (sparse) with weekly energy tolerance only.
% min tcap + Gamma*sum(r)
% s.t.
%   Lw + Vw + d <= tcap
%   Pmin_w <= Vw + d <= Pmax_w
%   |Δ(Vw + d)| <= r, 0 <= r <= Rmax_w
%   |sum(d over week)| <= tol_rel * sum(|Vw|)

    if nargin < 10 || isempty(autoRelaxRamp), autoRelaxRamp = true; end
    if nargin < 9  || isempty(tol_rel),       tol_rel       = 0.05; end

    N  = numel(Vw);
    assert(N == 168, 'Expected a 168-hour week.');

    nx = N; nt = 1; nr = N-1; nv = nx + nt + nr;

    % Objective (sparse)
    f = sparse(nv,1);
    f(N+1) = 1;
    if nr>0, f(N+1+(1:nr)) = Gamma; end

    % Bounds on variables
    lb = [-inf(nx,1); -inf; zeros(nr,1)];
    ub = [ inf(nx,1);  inf; Rmax_w*ones(nr,1)];
    lb(1:nx) = max(lb(1:nx), Pmin_w(:) - Vw(:));
    ub(1:nx) = min(ub(1:nx), Pmax_w(:) - Vw(:));

    % 1) Peak constraints
    A_peak = [speye(N), -ones(N,1), sparse(N,nr)];
    b_peak = -(Lw(:) + Vw(:));

    % 2) Ramp constraints on V_new
    ii = (1:nr)';
    E  = spalloc(nr, N, 2*nr);
    E(sub2ind([nr,N], ii, ii  )) = -1;
    E(sub2ind([nr,N], ii, ii+1)) =  1;
    dV   = diff(Vw(:));
    A_r1 = [ E,      sparse(nr,1), -speye(nr)];  b_r1 = -dV;
    A_r2 = [-E,      sparse(nr,1), -speye(nr)];  b_r2 =  dV;

    % 3) Weekly energy tolerance (one pair of rows)
    A_week_up = spalloc(1, nv, N);  A_week_up(1, 1:N) =  1;
    A_week_dn = spalloc(1, nv, N);  A_week_dn(1, 1:N) = -1;
    Eweek = sum(abs(Vw(:)));
    tolW  = tol_rel * max(1, Eweek);
    b_week_up = tolW;  b_week_dn = tolW;

    % Stack sparse inequalities
    A = [A_peak; A_r1; A_r2; A_week_up; A_week_dn];
    b = [b_peak; b_r1; b_r2; b_week_up; b_week_dn];
    Aeq = []; beq = [];

    opts = optimoptions('linprog','Algorithm','dual-simplex', ...
        'Display','none','ConstraintTolerance',1e-8);

    [v, ~, exitflag] = linprog(f, A, b, Aeq, beq, lb, ub, opts);

    if exitflag <= 0 && autoRelaxRamp
        % Retry once with 2x ramp allowance
        ub(end-(nr-1):end) = 2*Rmax_w;
        [v, ~, exitflag] = linprog(f, A, b, Aeq, beq, lb, ub, opts);
    end
    if exitflag <= 0
        error('Weekly LP infeasible (exitflag=%d). Loosen RampFrac or TolWeekly or increase HeadroomFrac.', exitflag);
    end

    d_opt  = v(1:N);
    t_peak = v(N+1);
    Vw_new = Vw(:) + d_opt;
end
