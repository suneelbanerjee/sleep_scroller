# sleep_scroller

A scrollable MATLAB viewer for a full night of intracranial sleep recordings. It draws sleep stages, slow oscillations, spindles, ATL bursts, and ATL/MTL ripples on one clock-time axis, so you can scan the whole night or zoom in on individual events.

The viewer displays existing detections. It does not run detection or plot raw LFP.

## Quick start

1. Clone the repo and add it to your MATLAB path.
2. Edit the three variables at the top of `build_night_view.m`:

   ```matlab
   subj     = 'NIHXXX';
   nightNum = 1;
   base     = '/path/to/d_Output';
   ```

3. Run `build_night_view`.

The viewer uses `uifigure`, so it needs a reasonably recent MATLAB release. A loader stops with an error if it finds no matching files; comment out that layer's section to view the rest.

## Layers

Lanes are ordered by `Rank`, the nominal event frequency in Hz, with the lowest at the bottom. Sleep stage is drawn behind all lanes.

| Layer | Rank | Bar height | Selectors |
|---|---|---|---|
| MTL ripples | 95 | Ripple-band amplitude | Session, Channel |
| ATL ripples | 90 | Ripple-band amplitude | Session, Channel |
| ATL bursts | 40 (chosen for placement) | Smoothed count of active units | Session, Device |
| Spindles | 14 | Spindle-band amplitude | Session |
| SOs | 1 | Fixed | Session |

## Controls

Scroll-wheel and keyboard controls work only while the cursor is over the plot.

| Input | Action |
|---|---|
| Scroll wheel, left/right arrows | Pan by 15% of the window |
| Shift + left/right | Pan by a full window |
| Up/down arrows | Zoom in/out through the window presets |
| Home/End | Jump to the start/end of the night |
| Slider | Scroll through the night |
| Window menu | Set the window length, or fit to one layer |
| Layers panel | Show/hide layers, toggle amplitude scaling, filter by session, channel, or device |

The same options can be scripted:

```matlab
scope.fitToRow('SOs');
scope.setRowVisible('ATL ripples', false);
scope.setScaleByAmp('Spindles', false);
scope.setFacet('MTL ripples', 'Channel', ["TT1" "TT2"]);
```

## Expected data

Paths are relative to `<base>/<subj>/`:

```text
<subj>_SessionList.mat
Staging/night<N>/StagingSummary_night<N>.mat
SO_Detection/AllSession_CleanAdj_MacroSOs_*_v5.mat
SpindleDetection/AllSession_CleanMacroSpindles_WakeRemoved_*.mat
RippleDetection/AllSession_CleanMacroRipples_*.mat
RippleDetection/<sessionID>/<subj>-<sessionID>-mtlMacroRipples_wake-cleaned_*.mat
BurstDetection/AllSessBurstDetect_*_wake-cleaned.mat
```

`SessionList` must contain `StartDateTime`, a struct array with the fields `SessionID`, `NightID`, and `StartDateTime`. Events are matched to sessions by `SessionID`.

## Adding a layer

Times can be `datetime` values or seconds from the start of the night.

```matlab
% Events with a start and an end
scope.addIntervalRow('My events', tStart, tEnd, ...
    'Rank', 20, 'Height', amplitude, 'Session', sessionID);

% Instantaneous events
scope.addPointRow('IEDs', eventTimes, 'Rank', 200);
```

See the header of `SleepScope.m` for all options.

## Reading the display

- **Ripple widths are inflated.** Ripples are drawn at least 1 s wide so they stay visible. Set `'MinWidth', 0` in `build_night_view.m` before judging overlap or timing against other events.
- **Bar heights are comparable only within a lane.** Each lane is scaled to its own maximum, and filtering does not rescale it. Events with no amplitude are drawn at full height.
- **SOs are not wake-cleaned by default.** Use `loadNightSOs(base, subj, nightNum, 'WakeCleaned', true)` to load the cleaned files.
- **Ripple times are shifted by 1000 samples.** This restores the 1 s trimmed from the start of each session by the ripple detector. Change it with `'SampleOffset'`.
- **All detections are assumed to be sampled at 1 kHz.**

## Files

| File | Purpose |
|---|---|
| `build_night_view.m` | Entry point: loads one night and adds each layer |
| `SleepScope.m` | Viewer class: figure, layers, scrolling, and filtering |
| `loadNight*.m` | One loader per event type |
| `nightSessions.m` | Finds the sessions and start times for a night |
| `parseStagingSummary.m` | Converts SleepSEEG staging output into bouts |
| `findEventCell.m` | Locates the detection cell array in a loaded file |
| `rippleEventBounds.m`, `rippleBandAmplitude.m`, `validateRippleStruct.m` | Ripple timing, amplitude, and consistency checks |
