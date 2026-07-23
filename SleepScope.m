classdef SleepScope < handle
%SLEEPSCOPE  Scrollable, layered viewer for a full night of sleep events.
%
%   The object owns the figure, the time axis, and the scroll machinery.
%   Content is added as independent layers, so each event type is one call
%   and rows can be added, hidden, or removed without touching anything
%   else.
%
%   Construction
%     scope = SleepScope(T0)                 % T0 = datetime of night start
%
%   Layers
%     scope.setBackground(tS, tE, catIdx, catNames)      % global state
%     scope.addIntervalRow('Spindles', tS, tE, ...)      % events with duration
%     scope.addPointRow('Spikes', t, ...)                % zero-duration events
%
%   Both row methods accept name/value options:
%     'Color'        1x3 RGB, or Gx3 when 'Group' is used
%     'Group'        integer vector (one per event) splitting the lane into
%                    sublanes -- this is the hook for grid vs depth, or for
%                    per-channel stacking
%     'GroupNames'   cellstr labels for those sublanes
%     'Alpha'        face alpha (interval rows)
%     'LineWidth'    tick width (point rows)
%
%   Times may be given as datetime, or as numeric seconds relative to T0.
%
%   Row management
%     scope.removeRow('Spindles')
%     scope.setRowVisible('Spindles', false)
%     scope.relayout()      % called automatically; recomputes lane heights

properties (SetAccess = private)
    Fig                     % uifigure
    Ax                      % uiaxes, x in seconds from T0, y in [0 1]
    T0 (1,1) datetime = NaT % time origin
    XMax (1,1) double = 0   % right edge of the time axis, in seconds
    Rows cell = {}          % cell array of row structs, top to bottom
    Bg = []                 % background layer struct, or []
end

properties
    LanePad (1,1) double = 0.12   % fraction of a lane left blank as gutter
end

properties (Access = private)
    Slider
    WinDrop
    RangeLbl
    RowPanel
    Legend
end

methods
    %% ---------------------------------------------------------------
    function obj = SleepScope(T0, varargin)
        p = inputParser;
        addParameter(p, 'Name', 'Sleep scope', @(x)ischar(x)||isstring(x));
        addParameter(p, 'Position', [80 80 1320 560], @isnumeric);
        parse(p, varargin{:});

        obj.T0 = T0;
        obj.buildUI(char(p.Results.Name), p.Results.Position);
    end

    %% ---------------------------------------------------------------
    function setBackground(obj, tS, tE, catIdx, catNames, varargin)
        %SETBACKGROUND  Translucent full-height bands for a global state.
        %   Sleep stage is the intended use, but anything piecewise-constant
        %   over the night works (e.g. wake-removal mask, NREM sessions).

        p = inputParser;
        addParameter(p, 'Colors', []);
        addParameter(p, 'Alpha', 0.35, @isscalar);
        parse(p, varargin{:});

        nCat   = numel(catNames);
        colors = p.Results.Colors;
        if isempty(colors), colors = SleepScope.defaultStageColors(catNames); end

        if ~isempty(obj.Bg) && isfield(obj.Bg,'H')
            delete(obj.Bg.H(isgraphics(obj.Bg.H)));
        end

        x1 = obj.toSec(tS);  x2 = obj.toSec(tE);
        obj.XMax = max([obj.XMax; x2(:)]);

        H = gobjects(nCat,1);
        for k = 1:nCat
            b = find(catIdx == k);
            if isempty(b)
                X = nan(4,1); Y = nan(4,1);
            else
                X = [x1(b)'; x2(b)'; x2(b)'; x1(b)'];
                Y = repmat([0;0;1;1], 1, numel(b));
            end
            H(k) = patch(obj.Ax, X, Y, colors(k,:), ...
                'FaceAlpha', p.Results.Alpha, 'EdgeColor','none', ...
                'DisplayName', char(catNames{k}), 'HitTest','off');
        end

        obj.Bg = struct('X1',x1,'X2',x2,'Cat',catIdx, ...
                        'Names',{catNames},'Colors',colors, ...
                        'Alpha',p.Results.Alpha,'H',H);
        obj.relayout();
    end

    %% ---------------------------------------------------------------
    function addIntervalRow(obj, name, tS, tE, varargin)
        %ADDINTERVALROW  One lane of events that have a duration.
        p = obj.rowParser();
        addParameter(p, 'Alpha', 0.85, @isscalar);
        parse(p, varargin{:});

        r = obj.newRow(name, 'interval', p.Results);
        r.X1 = obj.toSec(tS(:));
        r.X2 = obj.toSec(tE(:));
        r.MinWidth = p.Results.MinWidth;
        r.Alpha    = p.Results.Alpha;
        obj.XMax   = max([obj.XMax; r.X2]);

        obj.pushRow(r);
    end

    %% ---------------------------------------------------------------
    function addPointRow(obj, name, t, varargin)
        %ADDPOINTROW  One lane of zero-duration events, drawn as ticks.
        p = obj.rowParser();
        addParameter(p, 'LineWidth', 1, @isscalar);
        parse(p, varargin{:});

        r = obj.newRow(name, 'point', p.Results);
        r.X1 = obj.toSec(t(:));
        r.X2 = r.X1;
        r.LineWidth = p.Results.LineWidth;
        obj.XMax = max([obj.XMax; r.X1]);

        obj.pushRow(r);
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

    %% ---------------------------------------------------------------
    function relayout(obj)
        %RELAYOUT  Reassign lane geometry and redraw y-extents in place.
        vis = cellfun(@(r) r.Visible, obj.Rows);
        idx = find(vis);
        n   = numel(idx);

        % Hide graphics for rows switched off
        for i = 1:numel(obj.Rows)
            h = obj.Rows{i}.H;
            set(h(isgraphics(h)), 'Visible', ...
                matlab.lang.OnOffSwitchState(obj.Rows{i}.Visible));
        end

        tickY = []; tickL = {};
        for k = 1:n
            i  = idx(k);
            r  = obj.Rows{i};
            laneH = 1/max(n,1);
            top   = 1 - (k-1)*laneH;
            pad   = obj.LanePad * laneH;
            y0    = top - laneH + pad;
            y1    = top - pad;

            nG   = max(1, numel(r.H));
            subH = (y1 - y0)/nG;
            for g = 1:nG
                gy0 = y0 + (nG-g)*subH;
                gy1 = gy0 + subH;
                obj.setRowY(r, g, gy0, gy1);
            end
            tickY(end+1) = (y0+y1)/2;         %#ok<AGROW>
            tickL{end+1} = r.Name;            %#ok<AGROW>
        end

        [tickY, ord] = sort(tickY);
        obj.Ax.YTick = tickY;
        if ~isempty(ord), obj.Ax.YTickLabel = tickL(ord); else, obj.Ax.YTickLabel = {}; end

        % Background always behind the event rows
        if ~isempty(obj.Bg)
            hb = obj.Bg.H(isgraphics(obj.Bg.H));
            for j = 1:numel(hb), uistack(hb(j), 'bottom'); end
        end

        obj.rebuildLegend();
        obj.rebuildRowPanel();
        obj.refreshLimits();
    end
end

%% ===================================================================
methods (Access = private)

    function buildUI(obj, name, pos)
        obj.Fig = uifigure('Name', name, 'Position', pos, 'Color',[1 1 1]);

        gl = uigridlayout(obj.Fig, [3 2]);
        gl.RowHeight   = {'1x', 44, 30};
        gl.ColumnWidth = {'1x', 200};
        gl.Padding     = [12 10 12 10];

        obj.Ax = uiaxes(gl);
        obj.Ax.Layout.Row = 1; obj.Ax.Layout.Column = 1;
        hold(obj.Ax,'on');
        obj.Ax.YLim = [0 1];
        obj.Ax.Box = 'on';
        obj.Ax.XGrid = 'on';
        obj.Ax.GridAlpha = 0.25;
        obj.Ax.Layer = 'top';
        obj.Ax.Color = [1 1 1];
        obj.Ax.TickLabelInterpreter = 'none';
        xlabel(obj.Ax, 'Clock time');

        obj.RowPanel = uipanel(gl, 'Title','Layers', 'Scrollable','on');
        obj.RowPanel.Layout.Row = 1; obj.RowPanel.Layout.Column = 2;

        obj.Slider = uislider(gl);
        obj.Slider.Layout.Row = 2; obj.Slider.Layout.Column = [1 2];
        obj.Slider.MajorTicks = []; obj.Slider.MinorTicks = [];
        obj.Slider.Limits = [0 1]; obj.Slider.Value = 0;

        % Bottom controls live in a nested grid so their widths do not
        % dictate how wide the Layers panel is.
        ctrl = uigridlayout(gl, [1 5]);
        ctrl.Layout.Row = 3; ctrl.Layout.Column = [1 2];
        ctrl.ColumnWidth = {'1x', 110, 70, 70, 220};
        ctrl.Padding     = [0 0 0 0];
        ctrl.ColumnSpacing = 6;

        uilabel(ctrl); % spacer

        l1 = uilabel(ctrl,'Text','Window (min):','HorizontalAlignment','right');
        l1.Layout.Column = 2;

        obj.WinDrop = uidropdown(ctrl, ...
            'Items',{'1','5','15','30','60','120','240','Whole night'}, ...
            'Value','60');
        obj.WinDrop.Layout.Column = 3;

        l2 = uilabel(ctrl,'Text','Showing:','HorizontalAlignment','right');
        l2.Layout.Column = 4;

        obj.RangeLbl = uilabel(ctrl,'Text','','FontWeight','bold');
        obj.RangeLbl.Layout.Column = 5;

        obj.WinDrop.ValueChangedFcn    = @(s,e) obj.refreshLimits();
        obj.Slider.ValueChangingFcn    = @(s,e) obj.scrollTo(e.Value);
        obj.Slider.ValueChangedFcn     = @(s,e) obj.scrollTo(s.Value);
        obj.Fig.WindowScrollWheelFcn   = @(s,e) obj.onWheel(e);
    end

    %% ---- row plumbing --------------------------------------------
    function p = rowParser(~)
        p = inputParser;
        p.KeepUnmatched = false;
        addParameter(p, 'Color', []);
        addParameter(p, 'Group', []);
        addParameter(p, 'GroupNames', {});
        addParameter(p, 'MinWidth', 0, @isscalar);   % seconds; keeps brief
                                                     % events visible zoomed out
    end

    function r = newRow(~, name, type, opts)
        r = struct('Name',char(name), 'Type',type, 'Visible',true, ...
                   'X1',[], 'X2',[], 'Group',[], 'GroupNames',{{}}, ...
                   'Colors',[], 'Alpha',1, 'LineWidth',1, 'MinWidth',0, ...
                   'H',gobjects(0));
        g = opts.Group;
        if isempty(g), g = 1; end
        r.Group      = g(:);
        r.GroupNames = opts.GroupNames;
        r.Colors     = opts.Color;
    end

    function pushRow(obj, r)
        nG = max(1, max(r.Group));
        if isscalar(r.Group), r.Group = repmat(r.Group, numel(r.X1), 1); end
        if isempty(r.Colors)
            r.Colors = SleepScope.defaultRowColors(numel(obj.Rows)+1, nG);
        elseif size(r.Colors,1) == 1 && nG > 1
            r.Colors = SleepScope.shadeRamp(r.Colors, nG);
        end
        if isempty(r.GroupNames)
            r.GroupNames = arrayfun(@(k) sprintf('g%d',k), 1:nG, 'uni',0);
        end

        r.H = gobjects(nG,1);
        for g = 1:nG
            b = find(r.Group == g);
            dn = r.Name;
            if nG > 1, dn = sprintf('%s - %s', r.Name, r.GroupNames{g}); end
            switch r.Type
                case 'interval'
                    r.H(g) = patch(obj.Ax, nan(4,1), nan(4,1), r.Colors(g,:), ...
                        'FaceAlpha', r.Alpha, 'EdgeColor','none', ...
                        'DisplayName', dn, 'UserData', b);
                case 'point'
                    r.H(g) = line(obj.Ax, nan, nan, 'Color', r.Colors(g,:), ...
                        'LineWidth', r.LineWidth, 'DisplayName', dn, ...
                        'UserData', b);
            end
        end

        obj.Rows{end+1} = r;
        obj.relayout();
    end

    function setRowY(obj, r, g, y0, y1)
        %SETROWY  Write the x/y geometry for one group of one row.
        b = get(r.H(g), 'UserData');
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
                w  = max(x2 - x1, r.MinWidth);
                x2 = x1 + w;
                X = [x1'; x2'; x2'; x1'];
                Y = repmat([y0;y0;y1;y1], 1, numel(b));
                set(r.H(g), 'XData', X, 'YData', Y);
            case 'point'
                X = [x1'; x1'; nan(1,numel(b))];
                Y = repmat([y0;y1;NaN], 1, numel(b));
                set(r.H(g), 'XData', X(:), 'YData', Y(:));
        end
        obj.Ax.YLim = [0 1];
    end

    function i = findRow(obj, name)
        i = find(cellfun(@(r) strcmp(r.Name, char(name)), obj.Rows), 1);
    end

    %% ---- side panel and legend -----------------------------------
    function rebuildRowPanel(obj)
        delete(obj.RowPanel.Children);
        g = uigridlayout(obj.RowPanel, [max(numel(obj.Rows),1) 1]);
        g.RowHeight = repmat({26}, 1, max(numel(obj.Rows),1));
        g.Padding = [8 4 8 4];
        for i = 1:numel(obj.Rows)
            r = obj.Rows{i};
            cb = uicheckbox(g, 'Text', r.Name, 'Value', r.Visible);
            cb.FontColor = r.Colors(1,:) * 0.7;
            cb.ValueChangedFcn = @(s,e) obj.setRowVisible(r.Name, s.Value);
        end
    end

    function rebuildLegend(obj)
        h = gobjects(0); 
        if ~isempty(obj.Bg), h = [h; obj.Bg.H(:)]; end
        for i = 1:numel(obj.Rows)
            r = obj.Rows{i};
            if numel(r.H) > 1 && r.Visible   % groups need explaining;
                h = [h; r.H(:)];             %#ok<AGROW>  single rows are
            end                              % already named on the y axis
        end
        if isgraphics(obj.Legend), delete(obj.Legend); end
        if isempty(h), obj.Legend = gobjects(1); return; end
        obj.Legend = legend(obj.Ax, h, 'Orientation','horizontal', ...
            'Location','northoutside', 'Box','off', 'Interpreter','none');
    end

    %% ---- time axis and scrolling ---------------------------------
    function x = toSec(obj, t)
        if isdatetime(t)
            x = seconds(t(:) - obj.T0);
        else
            x = double(t(:));
        end
    end

    function w = winSeconds(obj)
        v = obj.WinDrop.Value;
        if strcmp(v,'Whole night')
            w = max(obj.XMax, 1);
        else
            w = str2double(v)*60;
        end
    end

    function refreshLimits(obj)
        w = obj.winSeconds();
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
        cand = [10 30 60 120 300 600 900 1800 3600 7200 14400];
        step = cand(find(span./cand <= 12, 1, 'first'));
        if isempty(step), step = 14400; end
        ticks = ceil(xl(1)/step)*step : step : xl(2);
        obj.Ax.XTick = ticks;
        obj.Ax.XTickLabel = cellstr(string(obj.T0 + seconds(ticks), 'HH:mm'));
        obj.RangeLbl.Text = sprintf('%s  \x2013  %s', ...
            char(obj.T0 + seconds(xl(1)), 'HH:mm:ss'), ...
            char(obj.T0 + seconds(xl(2)), 'HH:mm:ss'));
    end

    function onWheel(obj, evt)
        w = obj.winSeconds();
        obj.scrollTo(obj.Ax.XLim(1) + evt.VerticalScrollCount * 0.15 * w);
        obj.Slider.Value = min(max(obj.Ax.XLim(1), obj.Slider.Limits(1)), ...
                               obj.Slider.Limits(2));
    end
end

%% ===================================================================
methods (Static, Access = private)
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
        base = [0.20 0.55 0.35;    % SOs
                0.45 0.30 0.70;    % spindles
                0.85 0.45 0.10;    % bursts
                0.10 0.60 0.70;    % ATL ripples
                0.75 0.15 0.45;    % MTL ripples
                0.35 0.35 0.35];   % spikes / other
        c = base(mod(rowNo-1, size(base,1))+1, :);
        C = SleepScope.shadeRamp(c, nG);
    end

    function C = shadeRamp(c, nG)
        %SHADERAMP  Light-to-dark variants of one hue, for sublanes such as
        %           grid vs depth without losing the row's identity colour.
        if nG == 1, C = c; return; end
        f = linspace(0.45, 1.0, nG)';
        C = 1 - (1 - repmat(c, nG, 1)) .* repmat(f, 1, 3);
    end
end
end
