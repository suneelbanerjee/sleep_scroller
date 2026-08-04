classdef SleepScope < handle
%SLEEPSCOPE  Scrollable, layered viewer for a full night of sleep events.
%
%   The object owns the figure, the time axis, and the scroll machinery.
%   Content is added as independent layers, each of which appears in the
%   Layers panel with its own controls and can be toggled, filtered, or
%   removed without touching the others.
%
%   Layers differ only in how they claim vertical space:
%     Span = 'lane'  -> the layer gets its own horizontal row (default)
%     Span = 'full'  -> the layer spans the full height, drawn behind the
%                       lane layers.  For global state: sleep stage, wake
%                       masks, artifact epochs.
%
%   Lane order is set by 'Rank', intended to hold the nominal frequency of
%   the event in Hz.  Lanes sort ascending from the bottom, so the stack
%   reads as a frequency pyramid regardless of the order layers were added
%   in.  Lane height is 1/max(nLanes, LaneSlots).
%
%   FACETS
%   Per-event categorical metadata ('Session', 'Channel') can be attached
%   to a layer.  Each facet with more than one value gets a multi-select
%   list in the Layers panel, and only events whose facet values are all
%   selected are drawn.  This is how a 16-contact MTL ripple layer stays
%   usable: one lane, one selector, no lane explosion.
%
%   Construction
%     scope = SleepScope(T0, 'Info', 'NIH059  night 1')
%
%   Layers
%     scope.addBandRow('Sleep stage', tS, tE, catIdx, catNames)
%     scope.addIntervalRow('SOs', tS, tE, 'Rank', 1)
%     scope.addIntervalRow('MTL ripples', tS, tE, 'Rank', 95, ...
%           'Height', amp, 'Session', sessVec, 'Channel', chanVec)
%     scope.addPointRow('IEDs', t, 'Rank', 200)
%
%   Options on the lane methods:
%     'Rank'         nominal frequency in Hz; sets vertical position
%     'Color'        1x3 RGB, or Gx3 when 'Group' is used
%     'Group'        integer vector splitting the lane into sublanes
%     'GroupNames'   cellstr labels for those sublanes
%     'Session'      string per event; becomes a filterable facet
%     'Channel'      string per event; becomes a filterable facet
%     'Height'       raw per-event magnitude.  Bars are floored to the lane
%                    bottom and scaled so the layer maximum fills the lane.
%                    Normalisation is over ALL events, not just the visible
%                    ones, so filtering does not silently rescale the axis.
%                    Toggle with the "Scale by amplitude" checkbox.
%     'MinHeight'    smallest drawn fraction of the lane, default 0.02
%     'MinWidth'     seconds; floors the drawn width.  Display-only.
%     'Alpha', 'LineWidth'
%
%   Times may be datetime, or numeric seconds relative to T0.
%
%   Navigation and management
%     scope.fitToRow('SOs')
%     scope.setRowVisible('SOs', false)
%     scope.setFacet('MTL ripples', 'Channel', ["TT1" "TT2"])
%     scope.setScaleByAmp('Spindles', false)
%     scope.removeRow('SOs')

properties (SetAccess = private)
    Fig
    Ax
    T0 (1,1) datetime = NaT
    XMax (1,1) double = 0
    Rows cell = {}
end

properties
    LanePad   (1,1) double = 0.12
    LaneSlots (1,1) double = 5
end

properties (Access = private)
    Slider
    WinDrop
    RangeLbl
    RowPanel
    InfoLbl
    Legend  = gobjects(1)
    FitSpan = []
    BaseWinItems = {'1','5','15','30','60','120','240','Whole night'}
end

methods
    %% ---------------------------------------------------------------
    function obj = SleepScope(T0, varargin)
        p = inputParser;
        addParameter(p, 'Name', 'Sleep scope', @(x)ischar(x)||isstring(x));
        addParameter(p, 'Info', '', @(x)ischar(x)||isstring(x));
        addParameter(p, 'Position', [60 60 1420 620], @isnumeric);
        parse(p, varargin{:});

        obj.T0 = T0;
        obj.buildUI(char(p.Results.Name), p.Results.Position);
        obj.setInfo(char(p.Results.Info));
        obj.relayout();
    end

    function setInfo(obj, txt)
        %SETINFO  Header text above the Layers panel (subject, night, etc).
        if isgraphics(obj.InfoLbl), obj.InfoLbl.Text = char(txt); end
    end

    %% ---------------------------------------------------------------
    function addBandRow(obj, name, tS, tE, catIdx, catNames, varargin)
        %ADDBANDROW  Full-height layer for a piecewise-constant state.
        p = inputParser;
        addParameter(p, 'Colors', []);
        addParameter(p, 'Alpha', 0.35, @isscalar);
        addParameter(p, 'MinWidth', 0, @isscalar);
        addParameter(p, 'Session', strings(0,1));
        parse(p, varargin{:});

        r            = obj.blankRow(name, 'interval');
        r.Span       = 'full';
        r.X1         = obj.toSec(tS);
        r.X2         = obj.toSec(tE);
        r.Group      = double(catIdx(:));
        r.GroupNames = cellstr(catNames);
        r.Alpha      = p.Results.Alpha;
        r.MinWidth   = p.Results.MinWidth;
        if ~isempty(p.Results.Session)
            r.Facets.Session = string(p.Results.Session(:));
        end

        colors = p.Results.Colors;
        if isempty(colors), colors = SleepScope.defaultStageColors(r.GroupNames); end
        r.Colors = colors;

        obj.pushRow(r);
    end

    %% ---------------------------------------------------------------
    function addIntervalRow(obj, name, tS, tE, varargin)
        p = SleepScope.laneParser();
        addParameter(p, 'Alpha', 0.85, @isscalar);
        parse(p, varargin{:});

        r       = obj.blankRow(name, 'interval');
        r.X1    = obj.toSec(tS);
        r.X2    = obj.toSec(tE);
        r.Alpha = p.Results.Alpha;
        r       = SleepScope.applyLaneOpts(r, p.Results);

        obj.pushRow(r);
    end

    %% ---------------------------------------------------------------
    function addPointRow(obj, name, t, varargin)
        p = SleepScope.laneParser();
        addParameter(p, 'LineWidth', 1, @isscalar);
        parse(p, varargin{:});

        r           = obj.blankRow(name, 'point');
        r.X1        = obj.toSec(t);
        r.X2        = r.X1;
        r.LineWidth = p.Results.LineWidth;
        r           = SleepScope.applyLaneOpts(r, p.Results);

        obj.pushRow(r);
    end

    %% ---------------------------------------------------------------
    function fitToRow(obj, name)
        i = obj.findRow(name);
        if isempty(i)
            warning('SleepScope:noRow','No layer named "%s".', char(name)); return;
        end
        r = obj.Rows{i};
        vis = r.X1(r.Active);
        if isempty(vis)
            warning('SleepScope:emptyRow','Layer "%s" has no visible events.', r.Name); return;
        end
        x0 = min(vis);
        x1 = max([r.X1(r.Active); r.X2(r.Active)]);
        w  = max(x1 - x0, 60);
        pd = 0.02 * w;
        obj.FitSpan = [max(0, x0 - pd), w + 2*pd];

        item = ['Fit: ' r.Name];
        if ~any(strcmp(obj.WinDrop.Items, item))
            obj.WinDrop.Items = [obj.WinDrop.Items, {item}];
        end
        obj.WinDrop.Value = item;

        obj.refreshLimits();
        obj.scrollTo(obj.FitSpan(1));
        obj.Slider.Value = min(max(obj.FitSpan(1), obj.Slider.Limits(1)), obj.Slider.Limits(2));
    end

    %% ---------------------------------------------------------------
    function removeRow(obj, name)
        i = obj.findRow(name);
        if isempty(i), return; end
        h = obj.Rows{i}.H;
        delete(h(isgraphics(h)));
        obj.Rows(i) = [];
        obj.relayout();
    end

    function setRowVisible(obj, name, tf)
        i = obj.findRow(name);
        if isempty(i), return; end
        obj.Rows{i}.Visible = logical(tf);
        obj.relayout();
    end

    function setScaleByAmp(obj, name, tf)
        %SETSCALEBYAMP  Toggle amplitude-proportional bar height.
        i = obj.findRow(name);
        if isempty(i), return; end
        obj.Rows{i}.ScaleByAmp = logical(tf);
        obj.relayout();
    end

    function setFacet(obj, name, facet, values)
        %SETFACET  Restrict a layer to events whose facet value is listed.
        i = obj.findRow(name);
        if isempty(i), return; end
        if ~isfield(obj.Rows{i}.Facets, facet), return; end
        obj.Rows{i}.FacetSel.(facet) = string(values(:));
        obj.Rows{i}.Active = obj.computeActive(obj.Rows{i});
        obj.relayout();
    end

    function f = facetValues(obj, name, facet)
        %FACETVALUES  Unique values available for a layer's facet.
        f = strings(0,1);
        i = obj.findRow(name);
        if isempty(i) || ~isfield(obj.Rows{i}.Facets, facet), return; end
        f = unique(obj.Rows{i}.Facets.(facet));
    end

    function n = numRows(obj), n = numel(obj.Rows); end

    %% ---------------------------------------------------------------
    function relayout(obj)
        for i = 1:numel(obj.Rows)
            h = obj.Rows{i}.H;
            set(h(isgraphics(h)), 'Visible', ...
                matlab.lang.OnOffSwitchState(obj.Rows{i}.Visible));
        end

        for i = 1:numel(obj.Rows)
            r = obj.Rows{i};
            if ~strcmp(r.Span, 'full'), continue; end
            for g = 1:numel(r.H)
                obj.setRowY(r, g, 0, 1);
            end
        end

        isLane = cellfun(@(r) strcmp(r.Span,'lane') && r.Visible, obj.Rows);
        idx    = find(isLane);
        n      = numel(idx);

        if n > 0
            ranks = nan(n,1);
            for k = 1:n
                if ~isempty(obj.Rows{idx(k)}.Rank)
                    ranks(k) = obj.Rows{idx(k)}.Rank;
                end
            end
            mx  = max([ranks(~isnan(ranks)); 0]);
            unr = find(isnan(ranks));
            ranks(unr) = mx + (1:numel(unr))';
            [~, ord] = sort(ranks, 'ascend');
            idx = idx(ord);
        end

        laneH = 1/max(n, obj.LaneSlots);
        tickY = zeros(n,1); tickL = cell(n,1);
        for k = 1:n
            r   = obj.Rows{idx(k)};
            pad = obj.LanePad * laneH;
            y0  = (k-1)*laneH + pad;
            y1  = k*laneH - pad;

            nG   = max(1, numel(r.H));
            subH = (y1 - y0)/nG;
            for g = 1:nG
                gy0 = y0 + (nG-g)*subH;
                obj.setRowY(r, g, gy0, gy0 + subH);
            end
            tickY(k) = (y0+y1)/2;
            tickL{k} = r.Name;
        end

        if n == 0
            obj.Ax.YTick = []; obj.Ax.YTickLabel = {};
        else
            obj.Ax.YTick = tickY; obj.Ax.YTickLabel = tickL;
        end
        obj.Ax.YLim = [0 1];

        obj.restack();
        obj.rebuildLegend();
        obj.rebuildRowPanel();
        obj.rebuildWindowItems();
        obj.refreshLimits();
    end
end

%% ===================================================================
methods (Access = private)

    function buildUI(obj, name, pos)
        obj.Fig = uifigure('Name', name, 'Position', pos, 'Color',[1 1 1]);

        gl = uigridlayout(obj.Fig, [3 6]);
        gl.RowHeight     = {'1x', 44, 30};
        gl.ColumnWidth   = {'1x', 100, 150, 70, 170, 250};
        gl.ColumnSpacing = 6;
        gl.Padding       = [12 10 12 10];

        obj.Ax = uiaxes(gl);
        obj.Ax.Layout.Row = 1; obj.Ax.Layout.Column = [1 5];
        hold(obj.Ax,'on');
        obj.Ax.YLim = [0 1];
        obj.Ax.Box = 'on';
        obj.Ax.XGrid = 'on';
        obj.Ax.GridAlpha = 0.25;
        obj.Ax.Layer = 'top';
        obj.Ax.Color = [1 1 1];
        obj.Ax.TickLabelInterpreter = 'none';
        xlabel(obj.Ax, 'Clock time');

        % Info header sits above the panel, inside the same column
        side = uigridlayout(gl, [2 1]);
        side.Layout.Row = 1; side.Layout.Column = 6;
        side.RowHeight = {26, '1x'};
        side.Padding = [0 0 0 0];
        side.RowSpacing = 4;

        obj.InfoLbl = uilabel(side, 'Text','', 'FontWeight','bold', ...
            'FontSize', 14, 'HorizontalAlignment','center');
        obj.InfoLbl.Layout.Row = 1;

        obj.RowPanel = uipanel(side, 'Title','Layers', ...
            'BackgroundColor',[0.97 0.97 0.97], 'BorderType','line');
        obj.RowPanel.Layout.Row = 2;

        obj.Slider = uislider(gl);
        obj.Slider.Layout.Row = 2; obj.Slider.Layout.Column = [1 5];
        obj.Slider.MajorTicks = []; obj.Slider.MinorTicks = [];
        obj.Slider.Limits = [0 1]; obj.Slider.Value = 0;

        l1 = uilabel(gl,'Text','Window (min):','HorizontalAlignment','right');
        l1.Layout.Row = 3; l1.Layout.Column = 2;

        obj.WinDrop = uidropdown(gl, 'Items', obj.BaseWinItems, 'Value','60');
        obj.WinDrop.Layout.Row = 3; obj.WinDrop.Layout.Column = 3;

        l2 = uilabel(gl,'Text','Showing:','HorizontalAlignment','right');
        l2.Layout.Row = 3; l2.Layout.Column = 4;

        obj.RangeLbl = uilabel(gl,'Text','','FontWeight','bold');
        obj.RangeLbl.Layout.Row = 3; obj.RangeLbl.Layout.Column = 5;

        obj.WinDrop.ValueChangedFcn  = @(s,e) obj.onWindowPick();
        obj.Slider.ValueChangingFcn  = @(s,e) obj.scrollTo(e.Value);
        obj.Slider.ValueChangedFcn   = @(s,e) obj.scrollTo(s.Value);
        obj.Fig.WindowScrollWheelFcn = @(s,e) obj.onWheel(e);
        obj.Fig.WindowKeyPressFcn    = @(s,e) obj.onKey(e);
    end

    %% ---- row plumbing --------------------------------------------
    function r = blankRow(~, name, type)
        r = struct('Name',char(name), 'Type',type, 'Span','lane', ...
                   'Rank',[], 'Visible',true, ...
                   'X1',[], 'X2',[], 'Group',[], 'GroupNames',{{}}, ...
                   'GroupIdx',{{}}, 'Colors',[], 'Alpha',1, 'LineWidth',1, ...
                   'MinWidth',0, 'AmpRaw',[], 'Amp',[], 'MinHeight',0.02, ...
                   'ScaleByAmp',true, 'Facets',struct(), 'FacetSel',struct(), ...
                   'Active',[], 'H',gobjects(0));
    end

    function pushRow(obj, r)
        nEv = numel(r.X1);
        if isempty(r.Group), r.Group = ones(nEv,1); end
        if isscalar(r.Group) && nEv ~= 1, r.Group = repmat(r.Group, nEv, 1); end
        nG = max([1; r.Group(:)]);

        if isempty(r.GroupNames)
            r.GroupNames = arrayfun(@(k) sprintf('g%d',k), 1:nG, 'uni',0);
        end
        if isempty(r.Colors)
            r.Colors = SleepScope.defaultRowColors(numel(obj.Rows)+1, nG);
        elseif size(r.Colors,1) == 1 && nG > 1
            r.Colors = SleepScope.shadeRamp(r.Colors, nG);
        end

        % Facets: validate lengths, default every value selected
        fn = fieldnames(r.Facets);
        for k = 1:numel(fn)
            v = string(r.Facets.(fn{k})(:));
            if numel(v) ~= nEv
                warning('SleepScope:facetLen', ...
                    '"%s": facet %s has %d values but %d events; dropping it.', ...
                    r.Name, fn{k}, numel(v), nEv);
                r.Facets = rmfield(r.Facets, fn{k});
                continue;
            end
            r.Facets.(fn{k})   = v;
            r.FacetSel.(fn{k}) = unique(v);
        end
        r.Active = obj.computeActive(r);

        % Normalise heights against the layer maximum over ALL events, so
        % filtering by session or channel does not rescale the lane and
        % make a filtered subset look uniformly taller than it is.
        if ~isempty(r.AmpRaw)
            if numel(r.AmpRaw) ~= nEv
                warning('SleepScope:heightLen', ...
                    '"%s": Height has %d values but %d events; ignoring Height.', ...
                    r.Name, numel(r.AmpRaw), nEv);
                r.AmpRaw = []; r.Amp = [];
            else
                mx = max(r.AmpRaw(~isnan(r.AmpRaw)));
                if isempty(mx) || mx <= 0
                    warning('SleepScope:heightScale', ...
                        '"%s": Height has no positive values; ignoring Height.', r.Name);
                    r.AmpRaw = []; r.Amp = [];
                else
                    nNaN = nnz(isnan(r.AmpRaw));
                    h    = r.AmpRaw / mx;
                    h(isnan(h)) = 1;
                    r.Amp = min(max(h, r.MinHeight), 1);
                    if nNaN > 0
                        warning('SleepScope:heightNaN', ...
                            '"%s": %d of %d events have NaN Height; drawn full height.', ...
                            r.Name, nNaN, nEv);
                    end
                end
            end
        end

        obj.XMax = max([obj.XMax; r.X1(:); r.X2(:)]);

        r.GroupIdx = cell(nG,1);
        r.H = gobjects(nG,1);
        for g = 1:nG
            r.GroupIdx{g} = find(r.Group == g);
            if nG == 1
                dn = r.Name;
            elseif strcmp(r.Span,'full')
                dn = r.GroupNames{g};
            else
                dn = sprintf('%s - %s', r.Name, r.GroupNames{g});
            end
            switch r.Type
                case 'interval'
                    r.H(g) = patch(obj.Ax, nan(4,1), nan(4,1), r.Colors(g,:), ...
                        'FaceAlpha', r.Alpha, 'EdgeColor','none', ...
                        'DisplayName', dn, 'HitTest','off');
                case 'point'
                    r.H(g) = line(obj.Ax, nan, nan, 'Color', r.Colors(g,:), ...
                        'LineWidth', r.LineWidth, 'DisplayName', dn, 'HitTest','off');
            end
        end

        obj.Rows{end+1} = r;
        obj.relayout();
    end

    function act = computeActive(~, r)
        n   = numel(r.X1);
        act = true(n,1);
        fn  = fieldnames(r.Facets);
        for k = 1:numel(fn)
            act = act & ismember(r.Facets.(fn{k}), r.FacetSel.(fn{k}));
        end
    end

    function setRowY(~, r, g, y0, y1)
        b = r.GroupIdx{g};
        if ~isempty(r.Active), b = b(r.Active(b)); end
        if isempty(b)
            if strcmp(r.Type,'interval')
                set(r.H(g), 'XData', nan(4,1), 'YData', nan(4,1));
            else
                set(r.H(g), 'XData', nan, 'YData', nan);
            end
            return;
        end
        x1 = r.X1(b);  x2 = r.X2(b);
        switch r.Type
            case 'interval'
                x2 = x1 + max(x2 - x1, r.MinWidth);
                X  = [x1'; x2'; x2'; x1'];
                if isempty(r.Amp) || ~r.ScaleByAmp
                    Y = repmat([y0;y0;y1;y1], 1, numel(b));
                else
                    yt = y0 + r.Amp(b)*(y1 - y0);
                    Y  = [repmat(y0,1,numel(b)); repmat(y0,1,numel(b)); yt(:)'; yt(:)'];
                end
                set(r.H(g), 'XData', X, 'YData', Y);
            case 'point'
                X = [x1'; x1'; nan(1,numel(b))];
                Y = repmat([y0;y1;NaN], 1, numel(b));
                set(r.H(g), 'XData', X(:), 'YData', Y(:));
        end
    end

    function restack(obj)
        for i = numel(obj.Rows):-1:1
            r = obj.Rows{i};
            if ~strcmp(r.Span,'full'), continue; end
            h = r.H(isgraphics(r.H));
            for j = 1:numel(h), uistack(h(j), 'bottom'); end
        end
    end

    function i = findRow(obj, name)
        i = find(cellfun(@(r) strcmp(r.Name, char(name)), obj.Rows), 1);
    end

    %% ---- Layers panel ---------------------------------------------
    function rebuildRowPanel(obj)
        if ~isgraphics(obj.RowPanel), return; end
        obj.RowPanel.Visible = 'on';
        delete(obj.RowPanel.Children);

        n = numel(obj.Rows);
        if n == 0
            g = uigridlayout(obj.RowPanel, [1 1]);
            g.Padding = [8 4 8 4];
            uilabel(g, 'Text','(no layers yet)', 'FontAngle','italic', ...
                'FontColor',[0.5 0.5 0.5]);
            return;
        end

        % Size each layer card by how many controls it needs
        heights = cell(1,n);
        for i = 1:n
            heights{i} = obj.cardHeight(obj.Rows{i});
        end
        g = uigridlayout(obj.RowPanel, [n 1]);
        g.RowHeight  = heights;
        g.Padding    = [6 4 6 4];
        g.RowSpacing = 6;
        g.Scrollable = 'on';

        for i = 1:n
            obj.buildCard(g, obj.Rows{i}, i);
        end
    end

    function rowH = cardRows(~, r)
        %CARDROWS  Heights of the controls in one layer card.
        %   Single source of truth: the panel sizer and the card builder
        %   both call this, so a card can never be allocated less space
        %   than it draws into (which was clipping the last label).
        rowH = {26};                                    % name checkbox
        if ~isempty(r.AmpRaw), rowH{end+1} = 24; end    % scale-by-amplitude
        fn = fieldnames(r.Facets);
        for k = 1:numel(fn)
            nv = numel(unique(r.Facets.(fn{k})));
            if nv > 1
                rowH{end+1} = 18;                          %#ok<AGROW> label
                rowH{end+1} = min(120, 22*min(nv,5));      %#ok<AGROW> list
            else
                rowH{end+1} = 18;                          %#ok<AGROW>
            end
        end
    end

    function h = cardHeight(obj, r)
        rowH = obj.cardRows(r);
        n    = numel(rowH);
        % control heights + inter-row spacing + the card's own padding
        h = sum([rowH{:}]) + 2*max(n-1,0) + 4;
    end

    function buildCard(obj, parent, r, idx)
        card = uipanel(parent, 'BorderType','none', ...
                       'BackgroundColor',[0.97 0.97 0.97]);
        card.Layout.Row = idx;

        fn   = fieldnames(r.Facets);
        rowH = obj.cardRows(r);
        nRow = numel(rowH);

        cg = uigridlayout(card, [nRow 1]);
        cg.RowHeight  = rowH;
        cg.Padding    = [4 2 4 2];
        cg.RowSpacing = 2;

        cb = uicheckbox(cg, 'Text', r.Name, 'Value', r.Visible, ...
                        'FontWeight','bold');
        cb.FontColor = r.Colors(1,:) * 0.7;
        cb.ValueChangedFcn = @(s,e) obj.setRowVisible(r.Name, s.Value);

        if ~isempty(r.AmpRaw)
            sc = uicheckbox(cg, 'Text','Scale by amplitude', ...
                            'Value', r.ScaleByAmp, 'FontSize', 11);
            sc.ValueChangedFcn = @(s,e) obj.setScaleByAmp(r.Name, s.Value);
        end

        for k = 1:numel(fn)
            vals = unique(r.Facets.(fn{k}));
            if numel(vals) > 1
                uilabel(cg, 'Text', [fn{k} ':'], 'FontSize', 11, ...
                        'FontColor',[0.35 0.35 0.35]);
                lb = uilistbox(cg, 'Items', cellstr(vals), ...
                    'Multiselect','on', 'FontSize', 11);
                sel = intersect(cellstr(vals), cellstr(r.FacetSel.(fn{k})), 'stable');
                if isempty(sel), sel = {}; end
                lb.Value = sel;
                lb.ValueChangedFcn = @(s,e) obj.setFacet(r.Name, fn{k}, string(s.Value));
            else
                uilabel(cg, 'Text', sprintf('%s: %s', fn{k}, vals(1)), ...
                    'FontSize', 11, 'FontColor',[0.45 0.45 0.45]);
            end
        end
    end

    function rebuildLegend(obj)
        h = gobjects(0);
        for i = 1:numel(obj.Rows)
            r = obj.Rows{i};
            if ~r.Visible, continue; end
            h = [h; r.H(:)];   %#ok<AGROW>
        end
        h = h(isgraphics(h));
        if isgraphics(obj.Legend), delete(obj.Legend); end
        if isempty(h), obj.Legend = gobjects(1); return; end
        obj.Legend = legend(obj.Ax, h, 'Orientation','horizontal', ...
            'Location','northoutside', 'Box','off', 'Interpreter','none');
    end

    function rebuildWindowItems(obj)
        if ~isgraphics(obj.WinDrop), return; end
        fits  = cellfun(@(r) ['Fit: ' r.Name], obj.Rows, 'uni', 0);
        items = [obj.BaseWinItems, fits];
        cur   = obj.WinDrop.Value;
        obj.WinDrop.Items = items;
        if any(strcmp(items, cur))
            obj.WinDrop.Value = cur;
        else
            obj.WinDrop.Value = '60';
            obj.FitSpan = [];
        end
    end

    %% ---- time axis and scrolling ---------------------------------
    function x = toSec(obj, t)
        if isdatetime(t), x = seconds(t(:) - obj.T0); else, x = double(t(:)); end
    end

    function w = winSeconds(obj)
        v = obj.WinDrop.Value;
        if startsWith(v, 'Fit: ')
            if isempty(obj.FitSpan), w = max(obj.XMax,1);
            else,                    w = obj.FitSpan(2); end
        elseif strcmp(v,'Whole night')
            w = max(obj.XMax, 1);
        else
            w = str2double(v)*60;
        end
    end

    function onWindowPick(obj)
        v = obj.WinDrop.Value;
        if startsWith(v, 'Fit: ')
            obj.fitToRow(extractAfter(v, 'Fit: '));
        else
            obj.FitSpan = [];
            obj.refreshLimits();
        end
    end

    function refreshLimits(obj)
        w        = obj.winSeconds();
        maxStart = max(0, obj.XMax - w);
        obj.Slider.Limits = [0 max(maxStart, eps)];
        obj.Slider.Enable = matlab.lang.OnOffSwitchState(maxStart > 0);
        obj.Slider.Value  = min(obj.Slider.Value, obj.Slider.Limits(2));
        obj.scrollTo(obj.Slider.Value);
    end

    function scrollTo(obj, x0)
        w  = obj.winSeconds();
        x0 = max(0, min(x0, max(0, obj.XMax - w)));
        obj.Ax.XLim = [x0, x0 + w];
        obj.updateTicks();
    end

    function updateTicks(obj)
        xl   = obj.Ax.XLim;
        span = diff(xl);
        cand = [1 5 10 30 60 120 300 600 900 1800 3600 7200 14400 ...
                21600 43200 86400 172800];
        step = cand(find(span./cand <= 12, 1, 'first'));
        if isempty(step), step = 172800; end
        ticks = ceil(xl(1)/step)*step : step : xl(2);

        % When the record spans more than a single night (pooled sessions
        % run across days), bare HH:mm ticks repeat every 24 h and cannot
        % be told apart, so fold the date into the labels and the range
        % readout.  A single night stays on the compact clock-only format.
        multiDay = obj.XMax > 26*3600;
        if multiDay
            if     span <= 3600,    fmt = 'HH:mm:ss';
            elseif span <= 2*86400, fmt = 'dd-MMM HH:mm';
            else,                   fmt = 'dd-MMM';
            end
            rfmt = 'dd-MMM HH:mm:ss';
        else
            if span <= 600, fmt = 'HH:mm:ss'; else, fmt = 'HH:mm'; end
            rfmt = 'HH:mm:ss';
        end

        obj.Ax.XTick      = ticks;
        obj.Ax.XTickLabel = cellstr(string(obj.T0 + seconds(ticks), fmt));
        obj.RangeLbl.Text = sprintf('%s  \x2013  %s', ...
            char(obj.T0 + seconds(xl(1)), rfmt), ...
            char(obj.T0 + seconds(xl(2)), rfmt));
    end

    function tf = pointerOverAxes(obj)
        %POINTEROVERAXES  Is the cursor inside the plot rectangle?
        %   The figure-level wheel and key callbacks fire wherever the
        %   pointer is, and the Layers panel does its own scrolling, so
        %   without this gate one wheel notch moved the clock AND the
        %   panel at the same time.  Gating on the cursor gives one rule:
        %   the plot responds when you are over the plot, and every
        %   control in the panel keeps its native wheel and arrow-key
        %   behaviour when you are over the panel.
        tf = false;
        try
            pt = obj.Fig.CurrentPoint;                 % px, figure frame
            ap = getpixelposition(obj.Ax, true);       % px, figure frame
            tf = pt(1) >= ap(1) && pt(1) <= ap(1)+ap(3) && ...
                 pt(2) >= ap(2) && pt(2) <= ap(2)+ap(4);
        catch
            tf = false;
        end
    end

    function syncSlider(obj)
        obj.Slider.Value = min(max(obj.Ax.XLim(1), obj.Slider.Limits(1)), ...
                               obj.Slider.Limits(2));
    end

    function nudge(obj, dx)
        obj.scrollTo(obj.Ax.XLim(1) + dx);
        obj.syncSlider();
    end

    function stepWindow(obj, dir)
        %STEPWINDOW  Move up or down the window-size presets.
        items = obj.BaseWinItems;
        cur   = find(strcmp(items, obj.WinDrop.Value), 1);
        if isempty(cur), cur = find(strcmp(items,'60'), 1); end
        obj.WinDrop.Value = items{min(max(cur + dir, 1), numel(items))};
        obj.FitSpan = [];
        obj.refreshLimits();
    end

    function onWheel(obj, evt)
        if ~obj.pointerOverAxes(), return; end
        obj.nudge(evt.VerticalScrollCount * 0.15 * obj.winSeconds());
    end

    function onKey(obj, evt)
        %ONKEY  Arrow-key navigation, under the same cursor rule as the wheel.
        %   left/right  pan by 15% of the window (shift: a full page)
        %   up/down     zoom in / out through the window presets
        %   home/end    jump to the start or end of the night
        if ~obj.pointerOverAxes(), return; end
        if any(strcmp(evt.Modifier,'shift')), f = 1.0; else, f = 0.15; end
        w = obj.winSeconds();
        switch evt.Key
            case 'leftarrow',  obj.nudge(-f*w);
            case 'rightarrow', obj.nudge( f*w);
            case 'uparrow',    obj.stepWindow(-1);
            case 'downarrow',  obj.stepWindow( 1);
            case 'home',       obj.scrollTo(0);          obj.syncSlider();
            case 'end',        obj.scrollTo(obj.XMax);   obj.syncSlider();
        end
    end
end

%% ===================================================================
methods (Static, Access = private)

    function p = laneParser()
        p = inputParser;
        addParameter(p, 'Rank', []);
        addParameter(p, 'Color', []);
        addParameter(p, 'Group', []);
        addParameter(p, 'GroupNames', {});
        addParameter(p, 'MinWidth', 0, @isscalar);
        addParameter(p, 'Height', []);
        addParameter(p, 'MinHeight', 0.02, @isscalar);
        addParameter(p, 'Session', strings(0,1));
        addParameter(p, 'Channel', strings(0,1));
        addParameter(p, 'Device', strings(0,1));
    end

    function r = applyLaneOpts(r, res)
        r.Span = 'lane';
        if ~isempty(res.Rank),       r.Rank       = double(res.Rank); end
        if ~isempty(res.Group),      r.Group      = double(res.Group(:)); end
        if ~isempty(res.GroupNames), r.GroupNames = cellstr(res.GroupNames); end
        if ~isempty(res.Color),      r.Colors     = res.Color; end
        if ~isempty(res.Height),     r.AmpRaw     = double(res.Height(:)); end
        if ~isempty(res.Session),    r.Facets.Session = string(res.Session(:)); end
        if ~isempty(res.Channel),    r.Facets.Channel = string(res.Channel(:)); end
        if ~isempty(res.Device),     r.Facets.Device  = string(res.Device(:)); end
        r.MinHeight = res.MinHeight;
        r.MinWidth  = res.MinWidth;
    end

    function C = defaultStageColors(names)
        map = struct('W',[0.90 0.62 0.20], 'R',[0.82 0.27 0.35], ...
                     'N1',[0.58 0.78 0.92], 'N2',[0.25 0.50 0.80], ...
                     'N3',[0.10 0.20 0.55]);
        C = zeros(numel(names),3);
        for k = 1:numel(names)
            f = char(names{k});
            if isfield(map,f), C(k,:) = map.(f); else, C(k,:) = [0.6 0.6 0.6]; end
        end
    end

    function C = defaultRowColors(rowNo, nG)
        base = [0.20 0.55 0.35; 0.45 0.30 0.70; 0.85 0.45 0.10; ...
                0.10 0.60 0.70; 0.75 0.15 0.45; 0.35 0.35 0.35];
        c = base(mod(rowNo-1, size(base,1))+1, :);
        C = SleepScope.shadeRamp(c, nG);
    end

    function C = shadeRamp(c, nG)
        if nG == 1, C = c; return; end
        f = linspace(0.45, 1.0, nG)';
        C = 1 - (1 - repmat(c, nG, 1)) .* repmat(f, 1, 3);
    end
end
end