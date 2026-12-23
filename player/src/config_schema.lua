-- Built-in core and player configuration schemas, category metadata, and
-- hot-update projection helpers (zero mpv dependency).

---@namespace elxosc
---@using elxosc
---@using elxosc.config
---@using elxosc.player

local color_mod = require 'src.foundation.color'
local locale_mod = require 'src.foundation.locale'
local player_theme_mod = require 'player.src.theme'

local ipairs = ipairs
local pairs = pairs
local Color = color_mod.Color
local PlayerThemeData = player_theme_mod.PlayerThemeData

---@class mod.player.src.config_schema
local M = {}

---@class player.ConfigCategoryInfo
---@field id           string
---@field label        string
---@field description  string
---@field icon         string
---@field order        integer
---@field parent?      string
---@field collapsible? boolean

---@type player.ConfigCategoryInfo[]
M.CATEGORIES = {
    {
        id = 'appearance',
        label = 'Appearance & Theme',
        description = 'Interface language, theme colors, controller surface, and typography.',
        icon = 'palette',
        order = 10
    },
    {
        id = 'interface',
        label = 'Interface & Controls',
        description = 'elxosc layout, timeline, toolbar controls, auto-hide, and diagnostics.',
        icon = 'tune',
        order = 15,
        collapsible = true
    },
    {
        id = 'layout',
        label = 'Layout',
        description = 'Scale, window chrome, and media information visibility.',
        icon = 'dashboard',
        order = 16,
        parent = 'interface'
    },
    {
        id = 'timeline',
        label = 'Timeline',
        description = 'Seeking behavior, chapter markers, and time formatting.',
        icon = 'linear_scale',
        order = 17,
        parent = 'interface'
    },
    {
        id = 'controls',
        label = 'Controls',
        description = 'Toolbar buttons, volume slider behavior, and hover feedback.',
        icon = 'tune',
        order = 18,
        parent = 'interface'
    },
    {
        id = 'auto_hide',
        label = 'Auto-Hide',
        description = 'Inactivity timeout, fade animation, and hover zones.',
        icon = 'visibility_off',
        order = 19,
        parent = 'interface'
    },
    {
        id = 'advanced',
        label = 'Advanced',
        description = 'Startup window, demo extension, and diagnostic logging.',
        icon = 'settings_applications',
        order = 20,
        parent = 'interface'
    },
    {
        id = 'playback',
        label = 'Playback',
        description = 'Looping, keep-open, speed, watch-later resume, and seeking.',
        icon = 'play_arrow',
        order = 30
    },
    {
        id = 'video',
        label = 'Video',
        description = 'Hardware decoding, display sync, debanding, and color equalizer.',
        icon = 'movie',
        order = 40
    },
    {
        id = 'rendering',
        label = 'Rendering',
        description = 'Video output driver, GPU API, scalers, and dithering.',
        icon = 'display_settings',
        order = 50
    },
    {
        id = 'audio',
        label = 'Audio',
        description = 'Volume limits, pitch correction, channel layout, and language.',
        icon = 'volume_up',
        order = 60
    },
    {
        id = 'subtitles',
        label = 'Subtitles',
        description = 'Subtitle visibility, auto-load matching, font styling, and delay.',
        icon = 'subtitles',
        order = 70
    },
    {
        id = 'window',
        label = 'Window',
        description = 'Fullscreen, always-on-top, borders, autofit, and cursor hiding.',
        icon = 'web_asset',
        order = 80
    },
    {
        id = 'demuxer',
        label = 'Demuxer & Cache',
        description = 'Read-ahead cache limits, playlist prefetch, and yt-dlp hook.',
        icon = 'storage',
        order = 90
    },
    {
        id = 'mpvnet',
        label = 'mpv.net',
        description = 'mpv.net frontend options stored in mpvnet.conf.',
        icon = 'apps',
        order = 95
    }
}

---@type config._ConfigItemOptions[]
M.CORE_SPECS = {
    {
        namespace = 'core',
        name = 'locale',
        type = 'string',
        default = 'auto',
        access = 'public',
        coerce = function (value)
            if value == 'auto' then
                return value
            end
            local tag = locale_mod.Locale.normalize(value)
            if not tag then
                return nil, 'Invalid interface language'
            end
            return tag
        end,
        meta = {
            category = 'appearance',
            group = 'Language',
            order = 0,
            label = 'Interface Language',
            description = 'Choose the language of the elxosc interface.',
            control = 'locale'
        }
    },
    {
        namespace = 'core.demo',
        name = 'enabled',
        type = 'boolean',
        default = true,
        access = 'public',
        meta = {
            category = 'advanced',
            group = 'Startup & Diagnostics',
            order = 10,
            label = 'Enable Demo Extension',
            description = 'Load the built-in development showcase during startup.',
            restart_required = true
        }
    },
    {
        namespace = 'core.define',
        name = 'window',
        type = 'number',
        default = 0.5,
        min = 0.05,
        max = 5.0,
        step = 0.05,
        access = 'public',
        meta = {
            category = 'advanced',
            group = 'Startup & Diagnostics',
            order = 20,
            label = 'Define Window Timeout',
            description = 'Maximum wait time for external extension payloads at startup.',
            unit = 's',
            restart_required = true
        }
    },
    {
        namespace = 'core.debug',
        name = 'enabled',
        type = 'boolean',
        default = true,
        access = 'public',
        meta = {
            category = 'advanced',
            group = 'Startup & Diagnostics',
            order = 30,
            label = 'Debug Logging',
            description = 'Emit diagnostic debug messages to the mpv console.'
        }
    },
    {
        namespace = 'core.debug',
        name = 'paint_bounds',
        type = 'boolean',
        default = false,
        access = 'public',
        meta = {
            category = 'advanced',
            group = 'Startup & Diagnostics',
            order = 35,
            label = 'Paint Layout Bounds',
            description = 'Draw render-tree bounding boxes and leaf centerlines to inspect layout alignment.'
        }
    }
}

---@type config._ConfigItemOptions[]
M.PLAYER_SPECS = {
    {
        namespace = 'player.layout',
        name = 'scale',
        type = 'number',
        default = 1.5,
        min = 0.5,
        max = 3.0,
        step = 0.05,
        meta = {
            category = 'layout',
            group = 'Layout & Window',
            order = 10,
            label = 'OSC Scale',
            description = 'Overall logical scale factor of the player controls.',
            unit = 'x'
        }
    },
    {
        namespace = 'player.layout',
        name = 'layout_option',
        type = 'enum',
        choices = { 'original', 'reduced' },
        default = 'original',
        meta = {
            category = 'layout',
            group = 'Layout & Window',
            order = 20,
            label = 'Control Layout',
            description = 'Switch between the full control bar and reduced minimal layout.',
            choice_labels = { original = 'Original', reduced = 'Reduced' }
        }
    },
    {
        namespace = 'player.layout',
        name = 'window_top_bar',
        type = 'enum',
        choices = { 'auto', 'yes', 'no' },
        default = 'auto',
        meta = {
            category = 'layout',
            group = 'Layout & Window',
            order = 30,
            label = 'Top Window Bar',
            description = 'Display the custom top window bar automatically, always, or never.',
            choice_labels = { auto = 'Auto', yes = 'Always', no = 'Never' }
        }
    },
    {
        namespace = 'player.layout',
        name = 'compact_mode',
        type = 'boolean',
        default = true,
        meta = {
            category = 'layout',
            group = 'Layout & Window',
            order = 40,
            label = 'Compact Mode',
            description = 'Hide extra jump buttons for a more compact bottom bar.'
        }
    },
    {
        namespace = 'player.layout',
        name = 'window_title',
        type = 'boolean',
        default = true,
        meta = {
            category = 'layout',
            group = 'Layout & Window',
            order = 50,
            label = 'Show Window Title',
            description = 'Render the media title inside the top window bar.'
        }
    },
    {
        namespace = 'player.layout',
        name = 'window_controls',
        type = 'boolean',
        default = true,
        meta = {
            category = 'layout',
            group = 'Layout & Window',
            order = 60,
            label = 'Show Window Controls',
            description = 'Render minimize, maximize, and close buttons in the top bar.'
        }
    },
    {
        namespace = 'player.layout',
        name = 'show_title',
        type = 'boolean',
        default = true,
        meta = {
            category = 'layout',
            group = 'Media Info',
            order = 70,
            label = 'Show Title',
            description = 'Display the media title above the timeline.'
        }
    },
    {
        namespace = 'player.layout',
        name = 'show_description',
        type = 'boolean',
        default = true,
        meta = {
            category = 'layout',
            group = 'Media Info',
            order = 80,
            label = 'Show Description',
            description = 'Display stream or file description metadata when available.'
        }
    },
    {
        namespace = 'player.layout',
        name = 'show_chapter_title',
        type = 'boolean',
        default = true,
        meta = {
            category = 'layout',
            group = 'Media Info',
            order = 90,
            label = 'Show Chapter Title',
            description = 'Display the active chapter title beside the playback time.'
        }
    },
    {
        namespace = 'player.auto_hide',
        name = 'enabled',
        type = 'boolean',
        default = true,
        meta = {
            category = 'auto_hide',
            group = 'Visibility',
            order = 10,
            label = 'Enable Auto-Hide',
            description = 'Automatically hide player controls after pointer inactivity.'
        }
    },
    {
        namespace = 'player.auto_hide',
        name = 'timeout',
        type = 'number',
        default = 1.5,
        min = 0,
        max = 10,
        step = 0.25,
        meta = {
            category = 'auto_hide',
            group = 'Visibility',
            order = 20,
            label = 'Hide Delay',
            description = 'Seconds of inactivity before hiding controls (0 disables timeout).',
            unit = 's'
        }
    },
    {
        namespace = 'player.auto_hide',
        name = 'fade_duration',
        type = 'number',
        default = 0.15,
        min = 0,
        max = 1.0,
        step = 0.05,
        meta = {
            category = 'auto_hide',
            group = 'Visibility',
            order = 30,
            label = 'Fade Duration',
            description = 'Fade in/out animation duration in seconds (0 disables fade).',
            unit = 's'
        }
    },
    {
        namespace = 'player.auto_hide',
        name = 'bottom_hover',
        type = 'boolean',
        default = true,
        meta = {
            category = 'auto_hide',
            group = 'Hover Zones',
            order = 40,
            label = 'Bottom Hover Zone',
            description = 'Reveal and retain controls when hovering near the bottom edge.'
        }
    },
    {
        namespace = 'player.auto_hide',
        name = 'hover_zone',
        type = 'number',
        default = 175,
        min = 40,
        max = 400,
        step = 5,
        integer = true,
        meta = {
            category = 'auto_hide',
            group = 'Hover Zones',
            order = 50,
            label = 'Bottom Zone Height',
            description = 'Logical bottom hover trigger height before scaling.',
            unit = 'px'
        }
    },
    {
        namespace = 'player.auto_hide',
        name = 'top_hover',
        type = 'boolean',
        default = true,
        meta = {
            category = 'auto_hide',
            group = 'Hover Zones',
            order = 60,
            label = 'Top Hover Zone',
            description = 'Reveal and retain controls when hovering near the top bar.'
        }
    },
    {
        namespace = 'player.auto_hide',
        name = 'top_hover_zone',
        type = 'number',
        default = 40,
        min = 16,
        max = 160,
        step = 4,
        integer = true,
        meta = {
            category = 'auto_hide',
            group = 'Hover Zones',
            order = 70,
            label = 'Top Zone Height',
            description = 'Logical top hover trigger height before scaling.',
            unit = 'px'
        }
    },
    {
        namespace = 'player.timeline',
        name = 'async_seek',
        type = 'boolean',
        default = true,
        aliases = { 'elxosc-timeline-async-seek' },
        meta = {
            category = 'timeline',
            group = 'Seeking',
            order = 10,
            label = 'Async Timeline Seek',
            description = 'Dispatch timeline scrub seeks asynchronously for smoother dragging.'
        }
    },
    {
        namespace = 'player.timeline',
        name = 'seekbar_keyframes',
        type = 'boolean',
        default = true,
        meta = {
            category = 'timeline',
            group = 'Seeking',
            order = 20,
            label = 'Keyframe Seeking',
            description = 'Snap seekbar drags to keyframes for faster preview.'
        }
    },
    {
        namespace = 'player.timeline',
        name = 'mouse_seek_pause',
        type = 'boolean',
        default = true,
        meta = {
            category = 'timeline',
            group = 'Seeking',
            order = 30,
            label = 'Pause While Dragging',
            description = 'Temporarily pause playback while dragging the seekbar.'
        }
    },
    {
        namespace = 'player.timeline',
        name = 'jump_mode',
        type = 'enum',
        choices = { 'relative', 'absolute' },
        default = 'relative',
        meta = {
            category = 'timeline',
            group = 'Seeking',
            order = 40,
            label = 'Jump Mode',
            description = 'Seek mode used by jump forward and backward buttons.',
            choice_labels = { relative = 'Relative', absolute = 'Absolute' }
        }
    },
    {
        namespace = 'player.timeline',
        name = 'jump_amount',
        type = 'number',
        default = 10,
        min = 1,
        max = 120,
        step = 1,
        integer = true,
        meta = {
            category = 'timeline',
            group = 'Seeking',
            order = 50,
            label = 'Jump Step',
            description = 'Primary jump button step interval in seconds.',
            unit = 's'
        }
    },
    {
        namespace = 'player.timeline',
        name = 'jump_more_amount',
        type = 'number',
        default = 60,
        min = 5,
        max = 600,
        step = 5,
        integer = true,
        meta = {
            category = 'timeline',
            group = 'Seeking',
            order = 60,
            label = 'Long Jump Step',
            description = 'Secondary long jump step interval in seconds.',
            unit = 's'
        }
    },
    {
        namespace = 'player.timeline',
        name = 'show_chapter_markers',
        type = 'boolean',
        default = true,
        meta = {
            category = 'timeline',
            group = 'Chapters & Progress',
            order = 70,
            label = 'Chapter Markers',
            description = 'Display chapter dividers along the seekbar.'
        }
    },
    {
        namespace = 'player.timeline',
        name = 'chapter_marker_style',
        type = 'enum',
        choices = { 'gap', 'bar', 'single-bar', 'triangle' },
        default = 'gap',
        meta = {
            category = 'timeline',
            group = 'Chapters & Progress',
            order = 80,
            label = 'Chapter Marker Style',
            description = 'Visual style of chapter markers on the timeline.',
            choice_labels = { gap = 'Gap', bar = 'Bar', ['single-bar'] = 'Single Bar', triangle = 'Triangle' }
        }
    },
    {
        namespace = 'player.timeline',
        name = 'chapter_hover_title',
        type = 'boolean',
        default = false,
        meta = {
            category = 'timeline',
            group = 'Chapters & Progress',
            order = 90,
            label = 'Hover Chapter Title',
            description = 'Show chapter title above the hovered seek preview.'
        }
    },
    {
        namespace = 'player.timeline',
        name = 'chapter_hover_subtitle',
        type = 'boolean',
        default = true,
        meta = {
            category = 'timeline',
            group = 'Chapters & Progress',
            order = 100,
            label = 'Hover Chapter Subtitle',
            description = 'Show chapter label beneath the hovered timestamp.'
        }
    },
    {
        namespace = 'player.timeline',
        name = 'persistent_progress',
        type = 'boolean',
        default = false,
        meta = {
            category = 'timeline',
            group = 'Chapters & Progress',
            order = 110,
            label = 'Persistent Progress Bar',
            description = 'Keep a slim progress bar visible when controls auto-hide.'
        }
    },
    {
        namespace = 'player.timeline',
        name = 'persistent_buffer',
        type = 'boolean',
        default = false,
        meta = {
            category = 'timeline',
            group = 'Chapters & Progress',
            order = 120,
            label = 'Persistent Buffer Range',
            description = 'Show buffered progress on the persistent bottom bar.'
        }
    },
    {
        namespace = 'player.timeline',
        name = 'time_format',
        type = 'enum',
        choices = { 'dynamic', 'fixed' },
        default = 'dynamic',
        meta = {
            category = 'timeline',
            group = 'Time Display',
            order = 130,
            label = 'Time Format',
            description = 'Omit zero hours dynamically or always show HH:MM:SS.',
            choice_labels = { dynamic = 'Dynamic', fixed = 'Fixed (HH:MM:SS)' }
        }
    },
    {
        namespace = 'player.timeline',
        name = 'time_ms',
        type = 'boolean',
        default = false,
        meta = {
            category = 'timeline',
            group = 'Time Display',
            order = 140,
            label = 'Show Milliseconds',
            description = 'Include milliseconds in playback timestamps.'
        }
    },
    {
        namespace = 'player.timeline',
        name = 'time_total',
        type = 'boolean',
        default = true,
        meta = {
            category = 'timeline',
            group = 'Time Display',
            order = 150,
            label = 'Show Total Duration',
            description = 'Display total duration instead of remaining time.'
        }
    },
    {
        namespace = 'player.timeline',
        name = 'unicode_minus',
        type = 'boolean',
        default = false,
        meta = {
            category = 'timeline',
            group = 'Time Display',
            order = 160,
            label = 'Unicode Minus Sign',
            description = 'Use a typographic minus sign for remaining duration.'
        }
    },
    {
        namespace = 'player.controls',
        name = 'volume_control',
        type = 'boolean',
        default = true,
        meta = {
            category = 'controls',
            group = 'Volume & Navigation',
            order = 10,
            label = 'Volume Control',
            description = 'Show the mute toggle and inline volume slider.'
        }
    },
    {
        namespace = 'player.controls',
        name = 'volume_control_type',
        type = 'enum',
        choices = { 'linear', 'logarithmic' },
        default = 'linear',
        meta = {
            category = 'controls',
            group = 'Volume & Navigation',
            order = 20,
            label = 'Volume Curve',
            description = 'Choose linear or logarithmic volume slider response.',
            choice_labels = { linear = 'Linear', logarithmic = 'Logarithmic' }
        }
    },
    {
        namespace = 'player.controls',
        name = 'jump_buttons',
        type = 'boolean',
        default = true,
        meta = {
            category = 'controls',
            group = 'Volume & Navigation',
            order = 30,
            label = 'Jump Buttons',
            description = 'Show jump forward/backward buttons when not in compact mode.'
        }
    },
    {
        namespace = 'player.controls',
        name = 'jump_icon_number',
        type = 'boolean',
        default = true,
        meta = {
            category = 'controls',
            group = 'Volume & Navigation',
            order = 40,
            label = 'Jump Icon Number',
            description = 'Display step seconds inside jump icons.'
        }
    },
    {
        namespace = 'player.controls',
        name = 'jump_softrepeat',
        type = 'boolean',
        default = true,
        meta = {
            category = 'controls',
            group = 'Volume & Navigation',
            order = 50,
            label = 'Jump Hold Repeat',
            description = 'Repeat jump seeks while holding the button.'
        }
    },
    {
        namespace = 'player.controls',
        name = 'chapter_skip_buttons',
        type = 'boolean',
        default = true,
        meta = {
            category = 'controls',
            group = 'Volume & Navigation',
            order = 60,
            label = 'Chapter Skip Buttons',
            description = 'Show previous and next chapter buttons.'
        }
    },
    {
        namespace = 'player.controls',
        name = 'chapter_softrepeat',
        type = 'boolean',
        default = false,
        meta = {
            category = 'controls',
            group = 'Volume & Navigation',
            order = 70,
            label = 'Chapter Hold Repeat',
            description = 'Repeat chapter skips while holding the button.'
        }
    },
    {
        namespace = 'player.controls',
        name = 'track_nextprev_buttons',
        type = 'boolean',
        default = true,
        meta = {
            category = 'controls',
            group = 'Volume & Navigation',
            order = 80,
            label = 'Playlist Next/Prev Buttons',
            description = 'Show previous and next playlist item buttons.'
        }
    },
    {
        namespace = 'player.controls',
        name = 'settings_button',
        type = 'boolean',
        default = true,
        meta = {
            category = 'controls',
            group = 'Toolbar Buttons',
            order = 90,
            label = 'Settings Button',
            description = 'Show the settings gear icon in the right control bar.'
        }
    },
    {
        namespace = 'player.controls',
        name = 'extension_popup_trigger',
        type = 'enum',
        choices = { 'hover_and_click', 'hover', 'click' },
        default = 'hover_and_click',
        meta = {
            category = 'controls',
            group = 'Extension Popup',
            order = 160,
            label = 'Extension Popup Trigger',
            description = 'How the bottom extension popup bar opens when interacting with its toolbar icon.',
            choice_labels = {
                hover_and_click = 'Hover or Click',
                hover = 'Hover Only',
                click = 'Click Only'
            }
        }
    },
    {
        namespace = 'player.controls',
        name = 'extension_popup_open_delay',
        type = 'number',
        default = 0.15,
        min = 0,
        max = 1,
        step = 0.05,
        meta = {
            category = 'controls',
            group = 'Extension Popup',
            order = 165,
            label = 'Popup Open Delay',
            description = 'Brief hover observation delay before expanding the extension popup bar.',
            unit = 's'
        }
    },
    {
        namespace = 'player.controls',
        name = 'extension_popup_close_delay',
        type = 'number',
        default = 0.22,
        min = 0,
        max = 1,
        step = 0.05,
        meta = {
            category = 'controls',
            group = 'Extension Popup',
            order = 170,
            label = 'Popup Close Delay',
            description = 'Hover bridge grace period before collapsing the extension popup bar after pointer leave.',
            unit = 's'
        }
    },
    {
        namespace = 'player.controls',
        name = 'extension_popup_animation_duration',
        type = 'number',
        default = 0.14,
        min = 0,
        max = 0.5,
        step = 0.02,
        meta = {
            category = 'controls',
            group = 'Extension Popup',
            order = 175,
            label = 'Popup Animation Duration',
            description = 'Duration of the extension popup fade and slide transition (0 disables animation).',
            unit = 's'
        }
    },
    {
        namespace = 'player.controls',
        name = 'ontop_button',
        type = 'boolean',
        default = true,
        meta = {
            category = 'controls',
            group = 'Toolbar Buttons',
            order = 100,
            label = 'Pin On-Top Button',
            description = 'Show the window always-on-top toggle button.'
        }
    },
    {
        namespace = 'player.controls',
        name = 'download_button',
        type = 'boolean',
        default = true,
        meta = {
            category = 'controls',
            group = 'Toolbar Buttons',
            order = 110,
            label = 'Download Button',
            description = 'Show the yt-dlp download button for stream URLs.'
        }
    },
    {
        namespace = 'player.controls',
        name = 'info_button',
        type = 'boolean',
        default = false,
        meta = {
            category = 'controls',
            group = 'Toolbar Buttons',
            order = 120,
            label = 'Stats Info Button',
            description = 'Show the playback statistics toggle button.'
        }
    },
    {
        namespace = 'player.controls',
        name = 'screenshot_button',
        type = 'boolean',
        default = false,
        meta = {
            category = 'controls',
            group = 'Toolbar Buttons',
            order = 130,
            label = 'Screenshot Button',
            description = 'Show the screenshot capture button.'
        }
    },
    {
        namespace = 'player.controls',
        name = 'screenshot_flag',
        type = 'enum',
        choices = { 'subtitles', 'video', 'window', 'each-frame' },
        default = 'subtitles',
        meta = {
            category = 'controls',
            group = 'Toolbar Buttons',
            order = 140,
            label = 'Screenshot Mode',
            description = 'mpv screenshot capture flag.',
            choice_labels = {
                subtitles = 'Subtitles',
                video = 'Video Only',
                window = 'Window',
                ['each-frame'] = 'Each Frame'
            }
        }
    },
    {
        namespace = 'player.controls',
        name = 'loop_button',
        type = 'boolean',
        default = false,
        meta = {
            category = 'controls',
            group = 'Toolbar Buttons',
            order = 150,
            label = 'Loop File Button',
            description = 'Show the single-file loop toggle button.'
        }
    },
    {
        namespace = 'player.controls',
        name = 'loop_in_pause',
        type = 'boolean',
        default = true,
        meta = {
            category = 'controls',
            group = 'Toolbar Buttons',
            order = 160,
            label = 'Loop While Paused',
            description = 'Allow loop toggling behavior while playback is paused.'
        }
    },
    {
        namespace = 'player.controls',
        name = 'hover_scale',
        type = 'number',
        default = 1.15,
        min = 1.0,
        max = 1.5,
        step = 0.05,
        meta = {
            category = 'controls',
            group = 'Feedback',
            order = 170,
            label = 'Button Hover Scale',
            description = 'Scale factor applied to control icons on pointer hover.',
            unit = 'x'
        }
    },
    {
        namespace = 'player.controls',
        name = 'button_glow_amount',
        type = 'number',
        default = 5,
        min = 0,
        max = 20,
        step = 1,
        integer = true,
        meta = {
            category = 'controls',
            group = 'Feedback',
            order = 180,
            label = 'Button Hover Glow',
            description = 'Shadow blur radius rendered behind hovered control icons.',
            unit = 'px'
        }
    },
    {
        namespace = 'player.appearance',
        name = 'seekbar_progress_color',
        type = 'color',
        default = '#1D96F5',
        meta = {
            category = 'appearance',
            group = 'Accent & Seekbar',
            order = 10,
            label = 'Seekbar Accent Color',
            description = 'Primary played progress bar accent color.',
            control = 'color_swatches',
            presets = { '#1D96F5', '#2196F3', '#4CAF50', '#FF9800', '#E91E63', '#9C27B0', '#00BCD4' }
        }
    },
    {
        namespace = 'player.appearance',
        name = 'chapter_marker_color',
        type = 'color',
        default = '#FFFFFF',
        meta = {
            category = 'appearance',
            group = 'Accent & Seekbar',
            order = 20,
            label = 'Chapter Marker Color',
            description = 'Color of chapter markers along the seekbar.',
            control = 'color_swatches',
            presets = { '#FFFFFF', '#FFD54F', '#FF9800', '#4CAF50', '#E91E63' }
        }
    },
    {
        namespace = 'player.appearance',
        name = 'chapter_marker_current_color',
        type = 'color',
        default = '#9D96F5',
        meta = {
            category = 'appearance',
            group = 'Accent & Seekbar',
            order = 30,
            label = 'Active Chapter Marker',
            description = 'Highlight color of the active chapter marker.',
            control = 'color_swatches',
            presets = { '#9D96F5', '#FFD54F', '#80DEEA', '#FF8A65', '#FFFFFF' }
        }
    },
    {
        namespace = 'player.appearance',
        name = 'controller_color',
        type = 'color',
        default = '#000000B4',
        meta = {
            category = 'appearance',
            group = 'Surfaces & Text',
            order = 40,
            label = 'Controller Backdrop',
            description = 'Background color and alpha behind the bottom control bar.',
            control = 'color_swatches',
            presets = { '#000000B4', '#0D1117CC', '#1A1F2BD8', '#00000080', '#121212E6' }
        }
    },
    {
        namespace = 'player.appearance',
        name = 'title_color',
        type = 'color',
        default = '#FFFFFF',
        meta = {
            category = 'appearance',
            group = 'Surfaces & Text',
            order = 50,
            label = 'Title Text Color',
            description = 'Color of the media title text.',
            control = 'color_swatches',
            presets = { '#FFFFFF', '#E0E8F0', '#FFD54F', '#80DEEA' }
        }
    },
    {
        namespace = 'player.appearance',
        name = 'time_color',
        type = 'color',
        default = '#FFFFFF',
        meta = {
            category = 'appearance',
            group = 'Surfaces & Text',
            order = 60,
            label = 'Timestamp Color',
            description = 'Color of elapsed and total time text.',
            control = 'color_swatches',
            presets = { '#FFFFFF', '#CBD5E1', '#90CAF9', '#A5D6A7' }
        }
    },
    {
        namespace = 'player.appearance',
        name = 'playpause_color',
        type = 'color',
        default = '#FFFFFF',
        meta = {
            category = 'appearance',
            group = 'Surfaces & Text',
            order = 70,
            label = 'Play/Pause Icon Color',
            description = 'Foreground color of the center play/pause icon.',
            control = 'color_swatches',
            presets = { '#FFFFFF', '#1D96F5', '#FF9800', '#4CAF50', '#E91E63' }
        }
    },
    {
        namespace = 'player.appearance',
        name = 'hover_color',
        type = 'color',
        default = '#FFFFFF',
        meta = {
            category = 'appearance',
            group = 'Surfaces & Text',
            order = 80,
            label = 'Button Hover Color',
            description = 'Foreground color of hovered playback icons.',
            control = 'color_swatches',
            presets = { '#FFFFFF', '#64B5F6', '#FFD54F', '#80CBC4', '#F48FB1' }
        }
    },
    {
        namespace = 'player.appearance',
        name = 'seekbar_height',
        type = 'number',
        default = 2,
        min = 1,
        max = 10,
        step = 1,
        integer = true,
        meta = {
            category = 'appearance',
            group = 'Dimensions',
            order = 90,
            label = 'Seekbar Thickness',
            description = 'Height of the timeline bar in logical pixels.',
            unit = 'px'
        }
    },
    {
        namespace = 'player.appearance',
        name = 'title_font_size',
        type = 'number',
        default = 28,
        min = 14,
        max = 44,
        step = 1,
        integer = true,
        meta = {
            category = 'appearance',
            group = 'Dimensions',
            order = 100,
            label = 'Title Font Size',
            description = 'Font size of the media title above the timeline.',
            unit = 'px'
        }
    },
    {
        namespace = 'player.appearance',
        name = 'time_font_size',
        type = 'number',
        default = 18,
        min = 12,
        max = 28,
        step = 1,
        integer = true,
        meta = {
            category = 'appearance',
            group = 'Dimensions',
            order = 110,
            label = 'Time Font Size',
            description = 'Font size of playback timestamps.',
            unit = 'px'
        }
    },
    {
        namespace = 'player.appearance',
        name = 'controller_blur_radius',
        type = 'number',
        default = 75,
        min = 0,
        max = 150,
        step = 5,
        integer = true,
        meta = {
            category = 'appearance',
            group = 'Dimensions',
            order = 120,
            label = 'Backdrop Blur Radius',
            description = 'Soft fade height of the bottom controller backdrop.',
            unit = 'px'
        }
    }
}

---@type config._ConfigItemOptions[]
M.ALL_SPECS = {}
for _, spec in ipairs(M.CORE_SPECS) do
    M.ALL_SPECS[#M.ALL_SPECS + 1] = spec
end
for _, spec in ipairs(M.PLAYER_SPECS) do
    M.ALL_SPECS[#M.ALL_SPECS + 1] = spec
end

---@class player._ThemeKeyMapping
---@field field string
---@field color boolean?

---@type table<string, player._ThemeKeyMapping>
local THEME_KEY_MAP = {
    ['player.layout.layout_option'] = { field = 'layout_option' },
    ['player.layout.window_top_bar'] = { field = 'window_top_bar' },
    ['player.layout.compact_mode'] = { field = 'compact_mode' },
    ['player.layout.window_title'] = { field = 'window_title' },
    ['player.layout.window_controls'] = { field = 'window_controls' },
    ['player.layout.show_title'] = { field = 'show_title' },
    ['player.layout.show_description'] = { field = 'show_description' },
    ['player.layout.show_chapter_title'] = { field = 'show_chapter_title' },
    ['player.timeline.seekbar_keyframes'] = { field = 'seekbar_keyframes' },
    ['player.timeline.mouse_seek_pause'] = { field = 'mouse_seek_pause' },
    ['player.timeline.jump_mode'] = { field = 'jump_mode' },
    ['player.timeline.jump_amount'] = { field = 'jump_amount' },
    ['player.timeline.jump_more_amount'] = { field = 'jump_more_amount' },
    ['player.timeline.show_chapter_markers'] = { field = 'show_chapter_markers' },
    ['player.timeline.chapter_marker_style'] = { field = 'chapter_marker_style' },
    ['player.timeline.chapter_hover_title'] = { field = 'chapter_hover_title' },
    ['player.timeline.chapter_hover_subtitle'] = { field = 'chapter_hover_subtitle' },
    ['player.timeline.persistent_progress'] = { field = 'persistent_progress' },
    ['player.timeline.persistent_buffer'] = { field = 'persistent_buffer' },
    ['player.timeline.time_format'] = { field = 'time_format' },
    ['player.timeline.time_ms'] = { field = 'time_ms' },
    ['player.timeline.time_total'] = { field = 'time_total' },
    ['player.timeline.unicode_minus'] = { field = 'unicode_minus' },
    ['player.controls.volume_control'] = { field = 'volume_control' },
    ['player.controls.volume_control_type'] = { field = 'volume_control_type' },
    ['player.controls.jump_buttons'] = { field = 'jump_buttons' },
    ['player.controls.jump_icon_number'] = { field = 'jump_icon_number' },
    ['player.controls.jump_softrepeat'] = { field = 'jump_softrepeat' },
    ['player.controls.chapter_skip_buttons'] = { field = 'chapter_skip_buttons' },
    ['player.controls.chapter_softrepeat'] = { field = 'chapter_softrepeat' },
    ['player.controls.track_nextprev_buttons'] = { field = 'track_nextprev_buttons' },
    ['player.controls.settings_button'] = { field = 'settings_button' },
    ['player.controls.ontop_button'] = { field = 'ontop_button' },
    ['player.controls.download_button'] = { field = 'download_button' },
    ['player.controls.info_button'] = { field = 'info_button' },
    ['player.controls.screenshot_button'] = { field = 'screenshot_button' },
    ['player.controls.screenshot_flag'] = { field = 'screenshot_flag' },
    ['player.controls.loop_button'] = { field = 'loop_button' },
    ['player.controls.loop_in_pause'] = { field = 'loop_in_pause' },
    ['player.controls.hover_scale'] = { field = 'hover_scale' },
    ['player.controls.button_glow_amount'] = { field = 'button_glow_amount' },
    ['player.appearance.seekbar_progress_color'] = { field = 'seekbar_progress_color', color = true },
    ['player.appearance.chapter_marker_color'] = { field = 'chapter_marker_color', color = true },
    ['player.appearance.chapter_marker_current_color'] = { field = 'chapter_marker_current_color', color = true },
    ['player.appearance.controller_color'] = { field = 'controller_color', color = true },
    ['player.appearance.title_color'] = { field = 'title_color', color = true },
    ['player.appearance.time_color'] = { field = 'time_color', color = true },
    ['player.appearance.playpause_color'] = { field = 'playpause_color', color = true },
    ['player.appearance.hover_color'] = { field = 'hover_color', color = true },
    ['player.appearance.seekbar_height'] = { field = 'seekbar_height' },
    ['player.appearance.title_font_size'] = { field = 'title_font_size' },
    ['player.appearance.time_font_size'] = { field = 'time_font_size' },
    ['player.appearance.controller_blur_radius'] = { field = 'controller_blur_radius' }
}

M.THEME_KEY_MAP = THEME_KEY_MAP

---@param key string
---@return boolean
function M.is_player_theme_key(key)
    return THEME_KEY_MAP[key] ~= nil
end

---@param registry ConfigRegistry
---@return ConfigItem[]
function M.register_defaults(registry)
    local missing = {}
    for _, spec in ipairs(M.ALL_SPECS) do
        local key = spec.key
        if key == nil then
            if spec.namespace and spec.namespace ~= '' then
                key = spec.namespace .. '.' .. (spec.name or '')
            else
                key = spec.name or ''
            end
        end
        if not registry:has(key) then
            missing[#missing + 1] = spec
        end
    end
    if #missing == 0 then
        return {}
    end
    return registry:register_many(missing, { owner = 'core' })
end

---@param store      ConfigStore
---@param base_theme PlayerThemeData?
---@return PlayerThemeData
function M.derive_player_theme(store, base_theme)
    local base = base_theme or PlayerThemeData()
    local overrides = {}
    local changed = false
    for key, mapping in pairs(THEME_KEY_MAP) do
        if store:has(key) then
            local raw = store:get(key)
            if mapping.color then
                overrides[mapping.field] = Color.hex(
                    raw --[[@as string]]
                )
            else
                overrides[mapping.field] = raw
            end
            changed = true
        end
    end
    if not changed then
        return base
    end
    return base:copy_with(overrides)
end

---@class player.AutoHideConfigValues
---@field enabled        boolean
---@field timeout        number
---@field fade_duration  number
---@field bottom_hover   boolean
---@field hover_zone     number
---@field top_hover      boolean
---@field top_hover_zone number

---@class player.ExtensionPopupConfigValues
---@field trigger            PopoverTrigger
---@field open_delay         number
---@field close_delay        number
---@field animation_duration number

---@param store    ConfigStore
---@param key      string
---@param fallback any
---@return any
local function read_or(store, key, fallback)
    if store:has(key) then
        return store:get(key)
    end
    return fallback
end

---@param store    ConfigStore
---@param fallback player.AutoHideConfigValues
---@return player.AutoHideConfigValues
function M.read_auto_hide(store, fallback)
    return {
        enabled = read_or(store, 'player.auto_hide.enabled', fallback.enabled),
        timeout = read_or(store, 'player.auto_hide.timeout', fallback.timeout),
        fade_duration = read_or(store, 'player.auto_hide.fade_duration', fallback.fade_duration),
        bottom_hover = read_or(store, 'player.auto_hide.bottom_hover', fallback.bottom_hover),
        hover_zone = read_or(store, 'player.auto_hide.hover_zone', fallback.hover_zone),
        top_hover = read_or(store, 'player.auto_hide.top_hover', fallback.top_hover),
        top_hover_zone = read_or(store, 'player.auto_hide.top_hover_zone', fallback.top_hover_zone)
    }
end

---@param store    ConfigStore
---@param fallback player.ExtensionPopupConfigValues
---@return player.ExtensionPopupConfigValues
function M.read_extension_popup(store, fallback)
    return {
        trigger = read_or(store, 'player.controls.extension_popup_trigger', fallback.trigger),
        open_delay = read_or(store, 'player.controls.extension_popup_open_delay', fallback.open_delay),
        close_delay = read_or(store, 'player.controls.extension_popup_close_delay', fallback.close_delay),
        animation_duration = read_or(
            store, 'player.controls.extension_popup_animation_duration', fallback.animation_duration
        )
    }
end
---@param store    ConfigStore
---@param fallback number
---@return number
function M.read_scale(store, fallback)
    if store:has('player.layout.scale') then
        return store:get('player.layout.scale') --[[@as number]]
    end
    return fallback
end

--- Unified scale calculation for elxosc menu/settings overlays: combines a
--- Unified scale calculation for elxosc menu/settings overlays: reuses
--- `player.layout.scale` (default 1.5) while keeping a usable logical height
--- on smaller viewports.
---@param store   ConfigStore?
---@param avail_h number
---@return number
function M.resolve_overlay_scale(store, avail_h)
    local user_scale = store ~= nil and M.read_scale(store, 1.5) or 1.5
    if avail_h < 480 then
        return 1.0
    end
    -- Keep at least ~480 logical pixels of vertical room so sidebars and forms
    -- remain comfortable on 720p windows while allowing full 1.5x+ on 900p+.
    local max_for_height = avail_h / 480
    local combined = user_scale
    if combined > max_for_height then
        combined = max_for_height
    end
    if combined < 0.75 then
        return 0.75
    end
    if combined > 2.5 then
        return 2.5
    end
    return combined
end

return M
