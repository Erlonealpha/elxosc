-- Common mpv.conf and mpvnet.conf configuration schemas (zero mpv dependency).
-- Runtime default probing and mp.set_property synchronization live in
-- `host/mpv_config_bridge.lua`.

---@namespace elxosc
---@using elxosc
---@using elxosc.config
---@using elxosc.player

local schema_mod = require 'config.src.schema'

local ipairs = ipairs
local pairs = pairs
local pcall = pcall
local tostring = tostring
local type = type
local ConfigItem = schema_mod.ConfigItem

---@class mod.player.src.mpv_config_schema
local M = {}

---@param spec config._ConfigItemOptions
---@return config._ConfigItemOptions
local function clone_spec(spec)
    local copy = {}
    for key, value in pairs(spec) do
        copy[key] = value
    end
    return copy --[[@as config._ConfigItemOptions]]
end

---@type config._ConfigItemOptions[]
M.MPV_SPECS = {
    -- == Playback ===========================================================
    {
        namespace = 'mpv.playback',
        name = 'loop-file',
        type = 'enum',
        default = 'no',
        choices = { 'no', 'inf', 'yes' },
        access = 'public',
        meta = {
            category = 'playback',
            group = 'Loop & Resume',
            order = 10,
            label = 'Loop Current File',
            description = 'Repeat the currently playing file automatically.',
            hot_apply = true,
            mpv_property = 'loop-file'
        }
    },
    {
        namespace = 'mpv.playback',
        name = 'loop-playlist',
        type = 'enum',
        default = 'no',
        choices = { 'no', 'inf', 'force' },
        access = 'public',
        meta = {
            category = 'playback',
            group = 'Loop & Resume',
            order = 20,
            label = 'Loop Playlist',
            description = 'Loop playback across the entire playlist.',
            hot_apply = true,
            mpv_property = 'loop-playlist'
        }
    },
    {
        namespace = 'mpv.playback',
        name = 'keep-open',
        type = 'enum',
        default = 'no',
        choices = { 'no', 'yes', 'always' },
        access = 'public',
        meta = {
            category = 'playback',
            group = 'Loop & Resume',
            order = 30,
            label = 'Keep Open After End',
            description = 'Keep the player window open when playback reaches the end.',
            hot_apply = true,
            mpv_property = 'keep-open'
        }
    },
    {
        namespace = 'mpv.playback',
        name = 'save-position-on-quit',
        type = 'boolean',
        default = false,
        access = 'public',
        meta = {
            category = 'playback',
            group = 'Loop & Resume',
            order = 40,
            label = 'Save Position on Quit',
            description = 'Remember playback position when exiting mpv.',
            hot_apply = true,
            mpv_property = 'save-position-on-quit'
        }
    },
    {
        namespace = 'mpv.playback',
        name = 'resume-playback',
        type = 'boolean',
        default = true,
        access = 'public',
        meta = {
            category = 'playback',
            group = 'Loop & Resume',
            order = 50,
            label = 'Resume Saved Playback',
            description = 'Restore saved watch-later positions when reopening files.',
            restart_required = true,
            hot_apply = false,
            mpv_property = 'resume-playback'
        }
    },
    {
        namespace = 'mpv.playback',
        name = 'speed',
        type = 'number',
        default = 1.0,
        min = 0.25,
        max = 4.0,
        step = 0.05,
        access = 'public',
        meta = {
            category = 'playback',
            group = 'Speed & Seeking',
            order = 60,
            label = 'Playback Speed',
            description = 'Playback speed multiplier (1.0 is normal speed).',
            hot_apply = true,
            mpv_property = 'speed'
        }
    },
    {
        namespace = 'mpv.playback',
        name = 'pause',
        type = 'boolean',
        default = false,
        access = 'public',
        meta = {
            category = 'playback',
            group = 'Speed & Seeking',
            order = 70,
            label = 'Start Paused',
            description = 'Pause playback immediately when opening media.',
            hot_apply = true,
            mpv_property = 'pause'
        }
    },
    {
        namespace = 'mpv.playback',
        name = 'hr-seek',
        type = 'enum',
        default = 'default',
        choices = { 'no', 'absolute', 'yes', 'default' },
        access = 'public',
        meta = {
            category = 'playback',
            group = 'Speed & Seeking',
            order = 80,
            label = 'High-Resolution Seeking',
            description = 'Use precise frame-accurate seeking when possible.',
            hot_apply = true,
            mpv_property = 'hr-seek'
        }
    },
    {
        namespace = 'mpv.playback',
        name = 'hr-seek-framedrop',
        type = 'boolean',
        default = true,
        access = 'public',
        meta = {
            category = 'playback',
            group = 'Speed & Seeking',
            order = 90,
            label = 'Allow Framedrop During HR Seek',
            description = 'Allow skipping frames to speed up precise seeks.',
            hot_apply = true,
            mpv_property = 'hr-seek-framedrop'
        }
    },

    -- == Video ==============================================================
    {
        namespace = 'mpv.video',
        name = 'hwdec',
        type = 'enum',
        default = 'no',
        choices = { 'no', 'auto', 'auto-safe', 'auto-copy', 'd3d11va', 'd3d11va-copy', 'nvdec', 'nvdec-copy', 'vulkan' },
        access = 'public',
        meta = {
            category = 'video',
            group = 'Decoding & Processing',
            order = 10,
            label = 'Hardware Decoding',
            description = 'Hardware video decoding API mode.',
            hot_apply = true,
            mpv_property = 'hwdec'
        }
    },
    {
        namespace = 'mpv.video',
        name = 'video-sync',
        type = 'enum',
        default = 'audio',
        choices = { 'audio', 'display-resample', 'display-resample-vdrop', 'display-vdrop', 'display-adrop' },
        access = 'public',
        meta = {
            category = 'video',
            group = 'Decoding & Processing',
            order = 20,
            label = 'Video Sync Mode',
            description = 'Method used to synchronize video frames with display refresh.',
            hot_apply = true,
            mpv_property = 'video-sync'
        }
    },
    {
        namespace = 'mpv.video',
        name = 'interpolation',
        type = 'boolean',
        default = false,
        access = 'public',
        meta = {
            category = 'video',
            group = 'Decoding & Processing',
            order = 30,
            label = 'Temporal Interpolation',
            description = 'Reduce judder when video-sync uses a display-* mode.',
            hot_apply = true,
            mpv_property = 'interpolation'
        }
    },
    {
        namespace = 'mpv.video',
        name = 'deband',
        type = 'boolean',
        default = false,
        access = 'public',
        meta = {
            category = 'video',
            group = 'Decoding & Processing',
            order = 40,
            label = 'Deband Filter',
            description = 'Enable the built-in debanding shader to reduce color banding.',
            hot_apply = true,
            mpv_property = 'deband'
        }
    },
    {
        namespace = 'mpv.video',
        name = 'deinterlace',
        type = 'enum',
        default = 'no',
        choices = { 'no', 'yes', 'auto' },
        access = 'public',
        meta = {
            category = 'video',
            group = 'Decoding & Processing',
            order = 50,
            label = 'Deinterlace',
            description = 'Deinterlace interlaced video streams.',
            hot_apply = true,
            mpv_property = 'deinterlace'
        }
    },
    {
        namespace = 'mpv.video',
        name = 'video-aspect-override',
        type = 'enum',
        default = '-1',
        choices = { '-1', '16:9', '16:10', '4:3', '2.35:1', '1:1' },
        access = 'public',
        meta = {
            category = 'video',
            group = 'Decoding & Processing',
            order = 60,
            label = 'Aspect Ratio Override',
            description = 'Override video aspect ratio (-1 keeps source aspect).',
            hot_apply = true,
            mpv_property = 'video-aspect-override'
        }
    },
    {
        namespace = 'mpv.video',
        name = 'brightness',
        type = 'number',
        default = 0,
        min = -100,
        max = 100,
        step = 1,
        integer = true,
        access = 'public',
        meta = {
            category = 'video',
            group = 'Color Equalizer',
            order = 70,
            label = 'Brightness',
            description = 'Adjust video brightness (-100 to 100).',
            hot_apply = true,
            mpv_property = 'brightness'
        }
    },
    {
        namespace = 'mpv.video',
        name = 'contrast',
        type = 'number',
        default = 0,
        min = -100,
        max = 100,
        step = 1,
        integer = true,
        access = 'public',
        meta = {
            category = 'video',
            group = 'Color Equalizer',
            order = 80,
            label = 'Contrast',
            description = 'Adjust video contrast (-100 to 100).',
            hot_apply = true,
            mpv_property = 'contrast'
        }
    },
    {
        namespace = 'mpv.video',
        name = 'saturation',
        type = 'number',
        default = 0,
        min = -100,
        max = 100,
        step = 1,
        integer = true,
        access = 'public',
        meta = {
            category = 'video',
            group = 'Color Equalizer',
            order = 90,
            label = 'Saturation',
            description = 'Adjust video color saturation (-100 to 100).',
            hot_apply = true,
            mpv_property = 'saturation'
        }
    },
    {
        namespace = 'mpv.video',
        name = 'gamma',
        type = 'number',
        default = 0,
        min = -100,
        max = 100,
        step = 1,
        integer = true,
        access = 'public',
        meta = {
            category = 'video',
            group = 'Color Equalizer',
            order = 100,
            label = 'Gamma',
            description = 'Adjust video gamma (-100 to 100).',
            hot_apply = true,
            mpv_property = 'gamma'
        }
    },

    -- == Rendering ==========================================================
    {
        namespace = 'mpv.rendering',
        name = 'vo',
        type = 'enum',
        default = 'gpu',
        choices = { 'gpu', 'gpu-next', 'direct3d', 'sdl', 'null' },
        access = 'public',
        meta = {
            category = 'rendering',
            group = 'Output Backend',
            order = 10,
            label = 'Video Output (VO)',
            description = 'Video output driver used by mpv.',
            restart_required = true,
            hot_apply = false,
            mpv_property = 'vo'
        }
    },
    {
        namespace = 'mpv.rendering',
        name = 'gpu-api',
        type = 'enum',
        default = 'auto',
        choices = { 'auto', 'd3d11', 'vulkan', 'opengl' },
        access = 'public',
        meta = {
            category = 'rendering',
            group = 'Output Backend',
            order = 20,
            label = 'GPU API',
            description = 'Graphics API backend for gpu / gpu-next output.',
            restart_required = true,
            hot_apply = false,
            mpv_property = 'gpu-api'
        }
    },
    {
        namespace = 'mpv.rendering',
        name = 'gpu-context',
        type = 'enum',
        default = 'auto',
        choices = { 'auto', 'd3d11', 'winvk', 'win', 'angle' },
        access = 'public',
        meta = {
            category = 'rendering',
            group = 'Output Backend',
            order = 30,
            label = 'GPU Context',
            description = 'Windowing context backend for GPU rendering.',
            restart_required = true,
            hot_apply = false,
            mpv_property = 'gpu-context'
        }
    },
    {
        namespace = 'mpv.rendering',
        name = 'profile',
        type = 'enum',
        default = 'default',
        choices = { 'default', 'high-quality', 'fast', 'low-latency' },
        access = 'public',
        meta = {
            category = 'rendering',
            group = 'Output Backend',
            order = 40,
            label = 'Built-in Quality Profile',
            description = 'Base mpv quality preset applied on startup.',
            restart_required = true,
            hot_apply = false,
            mpv_property = 'profile'
        }
    },
    {
        namespace = 'mpv.rendering',
        name = 'scale',
        type = 'enum',
        default = 'lanczos',
        choices = { 'bilinear', 'spline36', 'lanczos', 'ewa_lanczos', 'ewa_lanczossharp', 'mitchell', 'hermite' },
        access = 'public',
        meta = {
            category = 'rendering',
            group = 'Scaling & Dithering',
            order = 50,
            label = 'Luma Upscaler (scale)',
            description = 'Filter used when upscaling video luminance.',
            hot_apply = true,
            mpv_property = 'scale'
        }
    },
    {
        namespace = 'mpv.rendering',
        name = 'cscale',
        type = 'enum',
        default = 'bilinear',
        choices = { 'bilinear', 'spline36', 'lanczos', 'ewa_lanczos', 'mitchell', 'sinc' },
        access = 'public',
        meta = {
            category = 'rendering',
            group = 'Scaling & Dithering',
            order = 60,
            label = 'Chroma Upscaler (cscale)',
            description = 'Filter used when upscaling chroma planes.',
            hot_apply = true,
            mpv_property = 'cscale'
        }
    },
    {
        namespace = 'mpv.rendering',
        name = 'dscale',
        type = 'enum',
        default = 'hermite',
        choices = { 'bilinear', 'hermite', 'mitchell', 'spline36', 'lanczos' },
        access = 'public',
        meta = {
            category = 'rendering',
            group = 'Scaling & Dithering',
            order = 70,
            label = 'Downscaler (dscale)',
            description = 'Filter used when downscaling video.',
            hot_apply = true,
            mpv_property = 'dscale'
        }
    },
    {
        namespace = 'mpv.rendering',
        name = 'tscale',
        type = 'enum',
        default = 'mitchell',
        choices = { 'oversample', 'linear', 'catmull_rom', 'mitchell', 'sphinx' },
        access = 'public',
        meta = {
            category = 'rendering',
            group = 'Scaling & Dithering',
            order = 80,
            label = 'Temporal Scaler (tscale)',
            description = 'Filter used for temporal interpolation.',
            hot_apply = true,
            mpv_property = 'tscale'
        }
    },
    {
        namespace = 'mpv.rendering',
        name = 'dither-depth',
        type = 'enum',
        default = 'auto',
        choices = { 'no', 'auto', '8', '10' },
        access = 'public',
        meta = {
            category = 'rendering',
            group = 'Scaling & Dithering',
            order = 90,
            label = 'Dither Depth',
            description = 'Target bit depth for output dithering.',
            hot_apply = true,
            mpv_property = 'dither-depth'
        }
    },
    {
        namespace = 'mpv.rendering',
        name = 'target-trc',
        type = 'enum',
        default = 'auto',
        choices = { 'auto', 'bt.1886', 'srgb', 'gamma2.2', 'pq', 'hlg' },
        access = 'public',
        meta = {
            category = 'rendering',
            group = 'Scaling & Dithering',
            order = 100,
            label = 'Target Transfer Curve',
            description = 'Transfer characteristic of the target display.',
            hot_apply = true,
            mpv_property = 'target-trc'
        }
    },

    -- == Audio ==============================================================
    {
        namespace = 'mpv.audio',
        name = 'volume',
        type = 'number',
        default = 100,
        min = 0,
        max = 150,
        step = 1,
        integer = true,
        access = 'public',
        meta = {
            category = 'audio',
            group = 'Volume & Mixing',
            order = 10,
            label = 'Default Volume',
            description = 'Initial and current playback volume percentage.',
            hot_apply = true,
            mpv_property = 'volume'
        }
    },
    {
        namespace = 'mpv.audio',
        name = 'volume-max',
        type = 'number',
        default = 130,
        min = 100,
        max = 200,
        step = 5,
        integer = true,
        access = 'public',
        meta = {
            category = 'audio',
            group = 'Volume & Mixing',
            order = 20,
            label = 'Maximum Volume',
            description = 'Upper volume amplification limit percentage.',
            hot_apply = true,
            mpv_property = 'volume-max'
        }
    },
    {
        namespace = 'mpv.audio',
        name = 'mute',
        type = 'boolean',
        default = false,
        access = 'public',
        meta = {
            category = 'audio',
            group = 'Volume & Mixing',
            order = 30,
            label = 'Mute Audio',
            description = 'Mute audio output.',
            hot_apply = true,
            mpv_property = 'mute'
        }
    },
    {
        namespace = 'mpv.audio',
        name = 'audio-pitch-correction',
        type = 'boolean',
        default = true,
        access = 'public',
        meta = {
            category = 'audio',
            group = 'Volume & Mixing',
            order = 40,
            label = 'Audio Pitch Correction',
            description = 'Preserve audio pitch when playback speed changes.',
            hot_apply = true,
            mpv_property = 'audio-pitch-correction'
        }
    },
    {
        namespace = 'mpv.audio',
        name = 'audio-normalize-downmix',
        type = 'boolean',
        default = false,
        access = 'public',
        meta = {
            category = 'audio',
            group = 'Volume & Mixing',
            order = 50,
            label = 'Normalize Surround Downmix',
            description = 'Prevent clipping when downmixing multichannel audio to stereo.',
            hot_apply = true,
            mpv_property = 'audio-normalize-downmix'
        }
    },
    {
        namespace = 'mpv.audio',
        name = 'audio-channels',
        type = 'enum',
        default = 'auto-safe',
        choices = { 'auto-safe', 'auto', 'stereo', '5.1', '7.1' },
        access = 'public',
        meta = {
            category = 'audio',
            group = 'Output & Tracks',
            order = 60,
            label = 'Audio Channels',
            description = 'Requested speaker channel layout.',
            restart_required = true,
            hot_apply = false,
            mpv_property = 'audio-channels'
        }
    },
    {
        namespace = 'mpv.audio',
        name = 'alang',
        type = 'string',
        default = '',
        allow_empty = true,
        access = 'public',
        meta = {
            category = 'audio',
            group = 'Output & Tracks',
            order = 70,
            label = 'Preferred Audio Languages',
            description = 'Comma-separated language codes (e.g. jpn,zh,en).',
            hot_apply = true,
            mpv_property = 'alang'
        }
    },
    {
        namespace = 'mpv.audio',
        name = 'audio-delay',
        type = 'number',
        default = 0.0,
        min = -10.0,
        max = 10.0,
        step = 0.05,
        access = 'public',
        meta = {
            category = 'audio',
            group = 'Output & Tracks',
            order = 80,
            label = 'Audio Delay (s)',
            description = 'Audio synchronization offset in seconds.',
            hot_apply = true,
            mpv_property = 'audio-delay'
        }
    },

    -- == Subtitles ==========================================================
    {
        namespace = 'mpv.subtitles',
        name = 'sub-visibility',
        type = 'boolean',
        default = true,
        access = 'public',
        meta = {
            category = 'subtitles',
            group = 'Selection & Visibility',
            order = 10,
            label = 'Show Subtitles',
            description = 'Display active subtitle track on screen.',
            hot_apply = true,
            mpv_property = 'sub-visibility'
        }
    },
    {
        namespace = 'mpv.subtitles',
        name = 'sub-auto',
        type = 'enum',
        default = 'exact',
        choices = { 'no', 'exact', 'fuzzy', 'all' },
        access = 'public',
        meta = {
            category = 'subtitles',
            group = 'Selection & Visibility',
            order = 20,
            label = 'Auto-Load External Subtitles',
            description = 'How aggressively mpv matches external subtitle files.',
            hot_apply = true,
            mpv_property = 'sub-auto'
        }
    },
    {
        namespace = 'mpv.subtitles',
        name = 'slang',
        type = 'string',
        default = '',
        allow_empty = true,
        access = 'public',
        meta = {
            category = 'subtitles',
            group = 'Selection & Visibility',
            order = 30,
            label = 'Preferred Subtitle Languages',
            description = 'Comma-separated language codes (e.g. chs,chi,zh,en).',
            hot_apply = true,
            mpv_property = 'slang'
        }
    },
    {
        namespace = 'mpv.subtitles',
        name = 'sub-font',
        type = 'string',
        default = 'sans-serif',
        allow_empty = true,
        access = 'public',
        meta = {
            category = 'subtitles',
            group = 'Styling & Placement',
            order = 40,
            label = 'Subtitle Font',
            description = 'Font family used for plain-text subtitles.',
            hot_apply = true,
            mpv_property = 'sub-font'
        }
    },
    {
        namespace = 'mpv.subtitles',
        name = 'sub-font-size',
        type = 'number',
        default = 55,
        min = 16,
        max = 120,
        step = 1,
        integer = true,
        access = 'public',
        meta = {
            category = 'subtitles',
            group = 'Styling & Placement',
            order = 50,
            label = 'Subtitle Font Size',
            description = 'Base font size for plain-text subtitles.',
            hot_apply = true,
            mpv_property = 'sub-font-size'
        }
    },
    {
        namespace = 'mpv.subtitles',
        name = 'sub-color',
        type = 'color',
        default = '#FFFFFFFF',
        access = 'public',
        meta = {
            category = 'subtitles',
            group = 'Styling & Placement',
            order = 60,
            label = 'Subtitle Text Color',
            description = 'Primary fill color for plain-text subtitles.',
            hot_apply = true,
            mpv_property = 'sub-color'
        }
    },
    {
        namespace = 'mpv.subtitles',
        name = 'sub-border-size',
        type = 'number',
        default = 3.0,
        min = 0.0,
        max = 10.0,
        step = 0.5,
        access = 'public',
        meta = {
            category = 'subtitles',
            group = 'Styling & Placement',
            order = 70,
            label = 'Subtitle Outline Width',
            description = 'Border thickness around plain-text subtitles.',
            hot_apply = true,
            mpv_property = 'sub-border-size'
        }
    },
    {
        namespace = 'mpv.subtitles',
        name = 'sub-pos',
        type = 'number',
        default = 100,
        min = 0,
        max = 150,
        step = 1,
        integer = true,
        access = 'public',
        meta = {
            category = 'subtitles',
            group = 'Styling & Placement',
            order = 80,
            label = 'Subtitle Vertical Position',
            description = 'Vertical placement percentage (100 is bottom edge).',
            hot_apply = true,
            mpv_property = 'sub-pos'
        }
    },
    {
        namespace = 'mpv.subtitles',
        name = 'sub-scale',
        type = 'number',
        default = 1.0,
        min = 0.25,
        max = 3.0,
        step = 0.05,
        access = 'public',
        meta = {
            category = 'subtitles',
            group = 'Styling & Placement',
            order = 90,
            label = 'Subtitle Scale',
            description = 'Overall scale factor applied to subtitles.',
            hot_apply = true,
            mpv_property = 'sub-scale'
        }
    },
    {
        namespace = 'mpv.subtitles',
        name = 'sub-delay',
        type = 'number',
        default = 0.0,
        min = -10.0,
        max = 10.0,
        step = 0.1,
        access = 'public',
        meta = {
            category = 'subtitles',
            group = 'Styling & Placement',
            order = 100,
            label = 'Subtitle Delay (s)',
            description = 'Subtitle synchronization offset in seconds.',
            hot_apply = true,
            mpv_property = 'sub-delay'
        }
    },
    {
        namespace = 'mpv.subtitles',
        name = 'sub-ass-override',
        type = 'enum',
        default = 'yes',
        choices = { 'no', 'yes', 'scale', 'force', 'strip' },
        access = 'public',
        meta = {
            category = 'subtitles',
            group = 'Styling & Placement',
            order = 110,
            label = 'ASS Style Override',
            description = 'Control whether user subtitle options override ASS styles.',
            hot_apply = true,
            mpv_property = 'sub-ass-override'
        }
    },

    -- == Window =============================================================
    {
        namespace = 'mpv.window',
        name = 'fullscreen',
        type = 'boolean',
        default = false,
        access = 'public',
        meta = {
            category = 'window',
            group = 'Window State',
            order = 10,
            label = 'Fullscreen',
            description = 'Display playback in fullscreen mode.',
            hot_apply = true,
            mpv_property = 'fullscreen'
        }
    },
    {
        namespace = 'mpv.window',
        name = 'ontop',
        type = 'boolean',
        default = false,
        access = 'public',
        meta = {
            category = 'window',
            group = 'Window State',
            order = 20,
            label = 'Always on Top',
            description = 'Keep the player window above other windows.',
            hot_apply = true,
            mpv_property = 'ontop'
        }
    },
    {
        namespace = 'mpv.window',
        name = 'border',
        type = 'boolean',
        default = true,
        access = 'public',
        meta = {
            category = 'window',
            group = 'Window State',
            order = 30,
            label = 'Window Border',
            description = 'Show native window border and title bar.',
            hot_apply = true,
            mpv_property = 'border'
        }
    },
    {
        namespace = 'mpv.window',
        name = 'keepaspect',
        type = 'boolean',
        default = true,
        access = 'public',
        meta = {
            category = 'window',
            group = 'Window State',
            order = 40,
            label = 'Keep Video Aspect',
            description = 'Maintain video aspect ratio when resizing the window.',
            hot_apply = true,
            mpv_property = 'keepaspect'
        }
    },
    {
        namespace = 'mpv.window',
        name = 'autofit',
        type = 'string',
        default = '',
        allow_empty = true,
        access = 'public',
        meta = {
            category = 'window',
            group = 'Sizing & Cursor',
            order = 50,
            label = 'Initial Window Size (autofit)',
            description = 'Initial window geometry (e.g. 70% or 1280x720).',
            hot_apply = true,
            mpv_property = 'autofit'
        }
    },
    {
        namespace = 'mpv.window',
        name = 'autofit-larger',
        type = 'string',
        default = '',
        allow_empty = true,
        access = 'public',
        meta = {
            category = 'window',
            group = 'Sizing & Cursor',
            order = 60,
            label = 'Maximum Auto-Fit Size',
            description = 'Upper size limit when fitting the window (e.g. 90%x90%).',
            hot_apply = true,
            mpv_property = 'autofit-larger'
        }
    },
    {
        namespace = 'mpv.window',
        name = 'window-scale',
        type = 'number',
        default = 1.0,
        min = 0.25,
        max = 3.0,
        step = 0.05,
        access = 'public',
        meta = {
            category = 'window',
            group = 'Sizing & Cursor',
            order = 70,
            label = 'Window Scale',
            description = 'Resize window relative to native video dimensions.',
            hot_apply = true,
            mpv_property = 'window-scale'
        }
    },
    {
        namespace = 'mpv.window',
        name = 'cursor-autohide',
        type = 'number',
        default = 1000,
        min = 0,
        max = 10000,
        step = 100,
        integer = true,
        access = 'public',
        meta = {
            category = 'window',
            group = 'Sizing & Cursor',
            order = 80,
            label = 'Cursor Auto-Hide (ms)',
            description = 'Milliseconds of mouse inactivity before hiding the cursor.',
            hot_apply = true,
            mpv_property = 'cursor-autohide'
        }
    },

    -- == Demuxer & Cache ====================================================
    {
        namespace = 'mpv.demuxer',
        name = 'cache',
        type = 'enum',
        default = 'auto',
        choices = { 'auto', 'yes', 'no' },
        access = 'public',
        meta = {
            category = 'demuxer',
            group = 'Cache & Buffering',
            order = 10,
            label = 'Demuxer Cache',
            description = 'Enable or disable the demuxer read-ahead cache.',
            restart_required = true,
            hot_apply = false,
            mpv_property = 'cache'
        }
    },
    {
        namespace = 'mpv.demuxer',
        name = 'demuxer-max-bytes',
        type = 'string',
        default = '150MiB',
        access = 'public',
        meta = {
            category = 'demuxer',
            group = 'Cache & Buffering',
            order = 20,
            label = 'Max Forward Cache Size',
            description = 'Maximum memory allowed for forward demuxer buffering.',
            restart_required = true,
            hot_apply = false,
            mpv_property = 'demuxer-max-bytes'
        }
    },
    {
        namespace = 'mpv.demuxer',
        name = 'demuxer-max-back-bytes',
        type = 'string',
        default = '50MiB',
        access = 'public',
        meta = {
            category = 'demuxer',
            group = 'Cache & Buffering',
            order = 30,
            label = 'Max Backward Cache Size',
            description = 'Maximum memory retained for already-played packets.',
            restart_required = true,
            hot_apply = false,
            mpv_property = 'demuxer-max-back-bytes'
        }
    },
    {
        namespace = 'mpv.demuxer',
        name = 'demuxer-readahead-secs',
        type = 'number',
        default = 20,
        min = 1,
        max = 300,
        step = 5,
        integer = true,
        access = 'public',
        meta = {
            category = 'demuxer',
            group = 'Cache & Buffering',
            order = 40,
            label = 'Readahead Duration (s)',
            description = 'Minimum seconds of media buffered ahead of playback.',
            hot_apply = true,
            mpv_property = 'demuxer-readahead-secs'
        }
    },
    {
        namespace = 'mpv.demuxer',
        name = 'prefetch-playlist',
        type = 'boolean',
        default = false,
        access = 'public',
        meta = {
            category = 'demuxer',
            group = 'Network & Playlist',
            order = 50,
            label = 'Prefetch Next Playlist Item',
            description = 'Open the next playlist entry before the current one ends.',
            hot_apply = true,
            mpv_property = 'prefetch-playlist'
        }
    },
    {
        namespace = 'mpv.demuxer',
        name = 'ytdl',
        type = 'boolean',
        default = true,
        access = 'public',
        meta = {
            category = 'demuxer',
            group = 'Network & Playlist',
            order = 60,
            label = 'Enable yt-dlp / youtube-dl Hook',
            description = 'Resolve streaming site URLs through yt-dlp.',
            restart_required = true,
            hot_apply = false,
            mpv_property = 'ytdl'
        }
    }
}

---@type config._ConfigItemOptions[]
M.MPVNET_SPECS = {
    {
        namespace = 'mpvnet',
        name = 'process-instance',
        type = 'enum',
        default = 'single',
        choices = { 'single', 'multi', 'queue' },
        access = 'public',
        meta = {
            category = 'mpvnet',
            group = 'Application',
            order = 10,
            label = 'Process Instance Mode',
            description = 'Control whether new files reuse one window, open new windows, or enqueue.',
            restart_required = true
        }
    },
    {
        namespace = 'mpvnet',
        name = 'dark-mode',
        type = 'enum',
        default = 'system',
        choices = { 'always', 'system', 'never' },
        access = 'public',
        meta = {
            category = 'mpvnet',
            group = 'Application',
            order = 20,
            label = 'Window Dark Mode',
            description = 'Dark theme mode for mpv.net window chrome and dialogs.',
            restart_required = true
        }
    },
    {
        namespace = 'mpvnet',
        name = 'start-size',
        type = 'enum',
        default = 'height-session',
        choices = { 'height-session', 'height-always', 'width-session', 'width-always', 'video', 'session', 'always' },
        access = 'public',
        meta = {
            category = 'mpvnet',
            group = 'Window & Startup',
            order = 30,
            label = 'Startup Window Sizing',
            description = 'How mpv.net sizes the window when opening media.',
            restart_required = true
        }
    },
    {
        namespace = 'mpvnet',
        name = 'auto-load-folder',
        type = 'boolean',
        default = true,
        access = 'public',
        meta = {
            category = 'mpvnet',
            group = 'Window & Startup',
            order = 40,
            label = 'Auto-Load Sibling Folder',
            description = 'Automatically load sibling media files from the opened folder into the playlist.',
            restart_required = true
        }
    },
    {
        namespace = 'mpvnet',
        name = 'remember-window-position',
        type = 'boolean',
        default = false,
        access = 'public',
        meta = {
            category = 'mpvnet',
            group = 'Window & Startup',
            order = 50,
            label = 'Remember Window Position',
            description = 'Restore the last mpv.net window coordinates on startup.',
            restart_required = true
        }
    },
    {
        namespace = 'mpvnet',
        name = 'remember-audio-device',
        type = 'boolean',
        default = false,
        access = 'public',
        meta = {
            category = 'mpvnet',
            group = 'Window & Startup',
            order = 60,
            label = 'Remember Audio Device',
            description = 'Remember the last selected audio output device.',
            restart_required = true
        }
    },
    {
        namespace = 'mpvnet',
        name = 'recent-count',
        type = 'number',
        default = 15,
        min = 0,
        max = 50,
        step = 1,
        integer = true,
        access = 'public',
        meta = {
            category = 'mpvnet',
            group = 'History & Paths',
            order = 70,
            label = 'Recent Files Count',
            description = 'Maximum number of entries kept in the recent files menu.',
            restart_required = true
        }
    },
    {
        namespace = 'mpvnet',
        name = 'minimum-aspect-ratio',
        type = 'number',
        default = 1.2,
        min = 0.5,
        max = 3.0,
        step = 0.1,
        access = 'public',
        meta = {
            category = 'mpvnet',
            group = 'Window & Startup',
            order = 80,
            label = 'Minimum Window Aspect Ratio',
            description = 'Minimum width-to-height ratio enforced for video windows.',
            restart_required = true
        }
    },
    {
        namespace = 'mpvnet',
        name = 'minimum-aspect-ratio-audio',
        type = 'number',
        default = 1.7,
        min = 0.5,
        max = 3.0,
        step = 0.1,
        access = 'public',
        meta = {
            category = 'mpvnet',
            group = 'Window & Startup',
            order = 90,
            label = 'Minimum Audio Window Aspect Ratio',
            description = 'Minimum width-to-height ratio used for audio-only playback.',
            restart_required = true
        }
    },
    {
        namespace = 'mpvnet',
        name = 'queue-files',
        type = 'boolean',
        default = false,
        access = 'public',
        meta = {
            category = 'mpvnet',
            group = 'History & Paths',
            order = 100,
            label = 'Queue Files by Default',
            description = 'Append newly opened files to the playlist instead of replacing it.',
            restart_required = true
        }
    },
    {
        namespace = 'mpvnet',
        name = 'startup-folder',
        type = 'string',
        default = '',
        allow_empty = true,
        access = 'public',
        meta = {
            category = 'mpvnet',
            group = 'History & Paths',
            order = 110,
            label = 'Startup Folder',
            description = 'Default folder used by mpv.net open dialogs.',
            restart_required = true
        }
    },
    {
        namespace = 'mpvnet',
        name = 'language',
        type = 'string',
        default = 'system',
        allow_empty = true,
        access = 'public',
        meta = {
            category = 'mpvnet',
            group = 'Application',
            order = 120,
            label = 'mpv.net UI Language',
            description = 'Language code for mpv.net menus and dialogs (system for OS default).',
            restart_required = true
        }
    },
    {
        namespace = 'mpvnet',
        name = 'media-info',
        type = 'boolean',
        default = true,
        access = 'public',
        meta = {
            category = 'mpvnet',
            group = 'Application',
            order = 130,
            label = 'Enable MediaInfo Integration',
            description = 'Enable MediaInfo inspection in mpv.net context menus.',
            restart_required = true
        }
    }
}

---@param spec             config._ConfigItemOptions
---@param runtime_defaults table<string, any>?
---@return config._ConfigItemOptions
local function apply_runtime_default(spec, runtime_defaults)
    if type(runtime_defaults) ~= 'table' then
        return spec
    end
    local full_key = spec.namespace .. '.' .. spec.name
    local candidate = runtime_defaults[full_key]
    if candidate == nil then
        candidate = runtime_defaults[spec.name]
    end
    if candidate == nil then
        return spec
    end
    local ok_item, probe_item = pcall(ConfigItem, spec)
    if not ok_item or probe_item == nil then
        return spec
    end
    local ok_val, normalized = (probe_item --[[@as ConfigItem]]):validate(candidate, type(candidate) == 'string')
    if not ok_val then
        return spec
    end
    local copy = clone_spec(spec)
    copy.default = normalized
    return copy
end

--- Register common mpv.conf schemas into `registry`, optionally seeding the
--- `default` layer with probed runtime values (falling back to static defaults).
---@param registry         ConfigRegistry
---@param runtime_defaults table<string, any>?
---@return ConfigItem[]
function M.register_mpv_defaults(registry, runtime_defaults)
    local items = {}
    for _, spec in ipairs(M.MPV_SPECS) do
        items[#items + 1] = registry:register(apply_runtime_default(spec, runtime_defaults))
    end
    return items
end

--- Register mpvnet.conf schemas into `registry`.
---@param registry ConfigRegistry
---@return ConfigItem[]
function M.register_mpvnet_defaults(registry)
    local items = {}
    for _, spec in ipairs(M.MPVNET_SPECS) do
        items[#items + 1] = registry:register(spec)
    end
    return items
end

--- Return `{ [config_key] = mpv_property_name }` for all hot-applicable mpv.*
--- items (excluding `restart_required = true`).
---@return table<string, string>
function M.hot_apply_map()
    local map = {}
    for _, spec in ipairs(M.MPV_SPECS) do
        local meta = spec.meta
        if type(meta) == 'table' and meta.hot_apply == true and meta.restart_required ~= true then
            local full_key = spec.namespace .. '.' .. spec.name
            map[full_key] = tostring(meta.mpv_property or spec.name)
        end
    end
    return map
end

return M
