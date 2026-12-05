-- deus0ww - 2026-10-22

local mp      = require 'mp'
local msg     = require 'mp.msg'
local opt     = require 'mp.options'
local utils   = require 'mp.utils'


local opts = {
    enabled               = false,      -- Master switch to enable/disable shaders
    always_fs_scale       = true,       -- Always set scale relative to fullscreen resolution
    set_timer             = 0,

    auto_switch           = true,       -- Auto switch shader preset base on path
    default_index         = 1,          -- Default shader set

    hifps_threshold       = 31,
    lowfps_threshold      = 15,

    preset_1_enabled      = true,
    preset_1_path         = 'rendered',
    preset_1_index        = 2,

    preset_2_enabled      = true,       -- Enable this preset
    preset_2_path         = 'anime',    -- Path search string (Lua pattern)
    preset_2_index        = 2,          -- Shader set index to enable

    preset_3_enabled      = true,
    preset_3_path         = 'cartoon',
    preset_3_index        = 2,

    preset_4_enabled      = false,
    preset_4_path         = '%[.+%]',
    preset_4_index        = 2,

    preset_hifps_enabled  = true,       -- Target frame time: 15ms
    preset_hifps_index    = 1,

    preset_lowfps_enabled = false,      -- Target frame time: 90ms
    preset_lowfps_index   = 1,

    preset_rgb_enabled    = false,
    preset_rgb_index      = 1,
}

local current_index, enabled = opts.default_index, opts.enabled
local function on_opts_update()
    enabled = opts.enabled
end
opt.read_options(opts, mp.get_script_name(), on_opts_update)
on_opts_update()



------------------
--- Properties ---
------------------
local props, last_shaders
local function reset()
    props = {
        ['dwidth']                   = -1,
        ['dheight']                  = -1,

        ['display-width']            = -1,
        ['display-height']           = -1,

        ['osd-dimensions/w']         = -1,
        ['osd-dimensions/h']         = -1,
        ['osd-dimensions/mt']        = -1,
        ['osd-dimensions/mb']        = -1,
        ['osd-dimensions/ml']        = -1,
        ['osd-dimensions/mr']        = -1,

        ['container-fps']            = -1,
        ['video-params/rotate']      = -1,
        ['video-params/colormatrix'] = '',
    }
end
reset()

local function is_initialized()
    return ((props['dwidth']                         >   0) and
            (props['dheight']                        >   0) and

            (props['display-width']                  >   0) and
            (props['display-height']                 >   0) and

            (props['osd-dimensions/w']               >   0) and
            (props['osd-dimensions/h']               >   0) and
            (props['osd-dimensions/mt']              >=  0) and
            (props['osd-dimensions/mb']              >=  0) and
            (props['osd-dimensions/ml']              >=  0) and
            (props['osd-dimensions/mr']              >=  0) and

            (props['container-fps']                  >   0) and
            (props['video-params/rotate']            >=  0) and

            (type(props['video-params/colormatrix']) == 'string') and
            (props['video-params/colormatrix']       ~= '') and
            true)
end



--------------------
--- Shader Utils ---
--------------------
local function is_high_fps() return props['container-fps'] >= opts.hifps_threshold  end
local function is_low_fps()  return props['container-fps'] <= opts.lowfps_threshold end
local function is_hdr()      return props['video-params/colormatrix']:find('bt.2020') ~= nil end
local function is_rgb()      return props['video-params/colormatrix']:find('rgb')     ~= nil end

local function get_scale()
    local rotated = (props['video-params/rotate'] % 180 ~= 0)
    local video_width  = rotated and props['dheight'] or props['dwidth']
    local video_height = rotated and props['dwidth']  or props['dheight']
    local scaled_width, scaled_height
    if opts.always_fs_scale then
        scaled_width  = props['display-width']
        scaled_height = props['display-height']
    else
        scaled_width  = props['osd-dimensions/w'] - props['osd-dimensions/ml'] - props['osd-dimensions/mr']
        scaled_height = props['osd-dimensions/h'] - props['osd-dimensions/mt'] - props['osd-dimensions/mb']
    end
    return math.min(scaled_width/video_width, scaled_height/video_height)
end

local function minmax(v, min, max)    return math.min(math.max(v, min), max) end
local function minmax_scale(min, max) return math.floor(minmax(get_scale(), min, max) + 0.11) end

local function format_status()
    local temp = (opts.always_fs_scale and 'FS ' or '') .. ('Scale: %.3f'):format(get_scale())
    if is_high_fps() then temp = temp .. ' HighFPS' end
    if is_low_fps()  then temp = temp .. ' LowFPS'  end
    if is_hdr()      then temp = temp .. ' HDR'     end
    if is_rgb()      then temp = temp .. ' RGB'     end
    return temp
end

local function set_scaler (o, scale, k) o[scale] = k end
local function set_scalers(o, scale, cscale, dscale)
    set_scaler (o, 'scale',  scale)
    set_scaler (o, 'cscale', cscale)
    set_scaler (o, 'dscale', dscale)
    return o
end
local function set_params(o, p)
    o['glsl-shader-opts'] = (utils.to_string(p):gsub('[^%w_.,=]', ''))
    return o;
end



--------------------
--- Shader Files ---
--------------------
local shaders_path = '~~/shaders/'

-- Adaptive Sharpen
-- https://gist.github.com/igv
-- https://github.com/flowreen/Miscellaneous-shaders/
local as_path = shaders_path .. 'adaptive-sharpen/'
local as     = {
    rgb     = as_path .. 'adaptive-sharpen.glsl',
    luma    = as_path .. 'adaptive-sharpen-luma.glsl',
    
    rgb2    = as_path .. 'Adaptive-sharpen-2p.glsl',
    luma2   = as_path .. 'Adaptive-sharpen-2p-luma.glsl',
}

-- AviSynthAiUpscale by Alexkral
-- https://github.com/Alexkral/AviSynthAiUpscale
local aiu_photo_path = shaders_path .. 'AiUpscale/Photo/'
local aiu_line_path  = shaders_path .. 'AiUpscale/LineArt/'

local aiu = {
	p2x1  = aiu_photo_path .. '2x/AiUpscale_Fast_2x_Photo.glsl',
	p2x1s = aiu_photo_path .. '2x/AiUpscale_Fast_Sharp_2x_Photo.glsl',
	p2x3  = aiu_photo_path .. '2x/AiUpscale_HQ_2x_Photo.glsl',
	p2x3s = aiu_photo_path .. '2x/AiUpscale_HQ_Sharp_2x_Photo.glsl',
	p2x2  = aiu_photo_path .. '2x/AiUpscale_Medium_2x_Photo.glsl',
	p2x2s = aiu_photo_path .. '2x/AiUpscale_Medium_Sharp_2x_Photo.glsl',
	
	p3x1  = aiu_photo_path .. '3x/AiUpscale_Fast_3x_Photo.glsl',
	p3x1s = aiu_photo_path .. '3x/AiUpscale_Fast_Sharp_3x_Photo.glsl',
	p3x3  = aiu_photo_path .. '3x/AiUpscale_HQ_3x_Photo.glsl',
	p3x3s = aiu_photo_path .. '3x/AiUpscale_HQ_Sharp_3x_Photo.glsl',
	p3x2  = aiu_photo_path .. '3x/AiUpscale_Medium_3x_Photo.glsl',
	p3x2s = aiu_photo_path .. '3x/AiUpscale_Medium_Sharp_3x_Photo.glsl',
	
	p4x1  = aiu_photo_path .. '4x/AiUpscale_Fast_4x_Photo.glsl',
	p4x1s = aiu_photo_path .. '4x/AiUpscale_Fast_Sharp_4x_Photo.glsl',
	p4x3  = aiu_photo_path .. '4x/AiUpscale_HQ_4x_Photo.glsl',
	p4x3s = aiu_photo_path .. '4x/AiUpscale_HQ_Sharp_4x_Photo.glsl',
	p4x2  = aiu_photo_path .. '4x/AiUpscale_Medium_4x_Photo.glsl',
	p4x2s = aiu_photo_path .. '4x/AiUpscale_Medium_Sharp_4x_Photo.glsl',
	
	l2x1  = aiu_line_path .. '2x/AiUpscale_Fast_2x_LineArt.glsl',
	l2x1s = aiu_line_path .. '2x/AiUpscale_Fast_Sharp_2x_LineArt.glsl',
	l2x3  = aiu_line_path .. '2x/AiUpscale_HQ_2x_LineArt.glsl',
	l2x3s = aiu_line_path .. '2x/AiUpscale_HQ_Sharp_2x_LineArt.glsl',
	l2x2  = aiu_line_path .. '2x/AiUpscale_Medium_2x_LineArt.glsl',
	l2x2s = aiu_line_path .. '2x/AiUpscale_Medium_Sharp_2x_LineArt.glsl',
	
	l3x1  = aiu_line_path .. '3x/AiUpscale_Fast_3x_LineArt.glsl',
	l3x1s = aiu_line_path .. '3x/AiUpscale_Fast_Sharp_3x_LineArt.glsl',
	l3x3  = aiu_line_path .. '3x/AiUpscale_HQ_3x_LineArt.glsl',
	l3x3s = aiu_line_path .. '3x/AiUpscale_HQ_Sharp_3x_LineArt.glsl',
	l3x2  = aiu_line_path .. '3x/AiUpscale_Medium_3x_LineArt.glsl',
	l3x2s = aiu_line_path .. '3x/AiUpscale_Medium_Sharp_3x_LineArt.glsl',
	
	l4x1  = aiu_line_path .. '4x/AiUpscale_Fast_4x_LineArt.glsl',
	l4x1s = aiu_line_path .. '4x/AiUpscale_Fast_Sharp_4x_LineArt.glsl',
	l4x3  = aiu_line_path .. '4x/AiUpscale_HQ_4x_LineArt.glsl',
	l4x3s = aiu_line_path .. '4x/AiUpscale_HQ_Sharp_4x_LineArt.glsl',
	l4x2  = aiu_line_path .. '4x/AiUpscale_Medium_4x_LineArt.glsl',
	l4x2s = aiu_line_path .. '4x/AiUpscale_Medium_Sharp_4x_LineArt.glsl',
}

-- Ani4K/SD by Sirosky
-- https://github.com/Sirosky/Upscale-Hub/releases/tag/Ani4k-v2-ArtCNN
-- https://github.com/Sirosky/Upscale-Hub/releases/tag/AniSD-ArtCNN
local ani_path = shaders_path .. 'Ani/'
local ani = {
	uhdc  = ani_path .. 'Ani4Kv2_ArtCNN_C4F32_i2_CMP.glsl',
	uhd   = ani_path .. 'Ani4Kv2_ArtCNN_C4F32_i2.glsl',
	sdc   = ani_path .. 'AniSD_ArtCNN_C4F32_i4_CMP.glsl',
	sd    = ani_path .. 'AniSD_ArtCNN_C4F32_i4.glsl',
}

-- Anime4KCPP Implementation by TianZerL
-- https://github.com/TianZerL/ACNetGLSL
local a4kcpp_path = shaders_path .. 'Anime4kCPP/'
local a4kcpp = {
	ac4bh    = a4kcpp_path .. 'acnet_f8b4_box_hdn.glsl',
	ac4b     = a4kcpp_path .. 'acnet_f8b4_box.glsl',
	ac4h     = a4kcpp_path .. 'acnet_f8b4_hdn.glsl',
	ac4      = a4kcpp_path .. 'acnet_f8b4.glsl',
	ac8bh    = a4kcpp_path .. 'acnet_f8b8_box_hdn.glsl',
	ac8b     = a4kcpp_path .. 'acnet_f8b8_box.glsl',
	ac8h     = a4kcpp_path .. 'acnet_f8b8_hdn.glsl',
	ac8      = a4kcpp_path .. 'acnet_f8b8.glsl',
	ac18bh   = a4kcpp_path .. 'acnet_f8b18_box_hdn.glsl',
	ac18b    = a4kcpp_path .. 'acnet_f8b18_box.glsl',
	ac18h    = a4kcpp_path .. 'acnet_f8b18_hdn.glsl',
	ac18     = a4kcpp_path .. 'acnet_f8b18.glsl',
	
	ar8bh    = a4kcpp_path .. 'arnet_f8b8_box_hdn.glsl',
	ar8b     = a4kcpp_path .. 'arnet_f8b8_box.glsl',
	ar8h     = a4kcpp_path .. 'arnet_f8b8_hdn.glsl',
	ar8      = a4kcpp_path .. 'arnet_f8b8.glsl',
	ar16bh   = a4kcpp_path .. 'arnet_f8b16_box_hdn.glsl',
	ar16b    = a4kcpp_path .. 'arnet_f8b16_box.glsl',
	ar816h   = a4kcpp_path .. 'arnet_f8b16_hdn.glsl',
	ar16     = a4kcpp_path .. 'arnet_f8b16.glsl',
	ar32bh   = a4kcpp_path .. 'arnet_f8b32_box_hdn.glsl',
	ar32b    = a4kcpp_path .. 'arnet_f8b32_box.glsl',
	ar32h    = a4kcpp_path .. 'arnet_f8b32_hdn.glsl',
	ar32     = a4kcpp_path .. 'arnet_f8b32.glsl',
	ar64bh   = a4kcpp_path .. 'arnet_f8b64_box_hdn.glsl',
	ar64b    = a4kcpp_path .. 'arnet_f8b64_box.glsl',
	ar64h    = a4kcpp_path .. 'arnet_f8b64_hdn.glsl',
	ar64     = a4kcpp_path .. 'arnet_f8b64.glsl',
}

-- AnimeJaNai
-- https://github.com/hooke007/mpv_PlayKit/wiki/4_GLSL
-- https://github.com/yorkyang2333/mpv-AnimeJaNai/tree/feat/iina-glsl/ports/mpv-glsl
local aj_path = shaders_path .. 'AnimeJaNai/'
local aj = {
	hd   = aj_path .. 'AnimeJaNaiV3L1_HD_x2.glsl',
	hds  = aj_path .. 'AnimeJaNaiV3L1_sharp_HD_x2.glsl',
	
	b    = aj_path .. 'AnimeJaNai_Balanced.glsl',
	f    = aj_path .. 'AnimeJaNai_Fast.glsl',
	p    = aj_path .. 'AnimeJaNai_Performance.glsl',
	s    = aj_path .. 'AnimeJaNai_Sharp.glsl',
}

-- ArtCNN by Artoriuz
-- https://github.com/Artoriuz/ArtCNN
local art_y_path   = shaders_path .. 'artcnn/Luma/'
local art_uv_path  = shaders_path .. 'artcnn/Chroma/'
local art_yuv_path = shaders_path .. 'artcnn/YCbCr/'
local artcnn   = {
    y32        = art_y_path   .. 'ArtCNN_C4F32.glsl',
    y32ll      = art_y_path   .. 'ArtCNN_C4F32_LL.glsl',
    y32sh      = art_y_path   .. 'ArtCNN_C4F32_SH.glsl',
    y32dn      = art_y_path   .. 'ArtCNN_C4F32_DN.glsl',
    y32ds      = art_y_path   .. 'ArtCNN_C4F32_DS.glsl',
    y16        = art_y_path   .. 'ArtCNN_C4F16.glsl',
    y16x       = art_y_path   .. 'ArtCNN_C4F16_DIV2K.glsl',
    y16ll      = art_y_path   .. 'ArtCNN_C4F16_LL.glsl',
    y16sh      = art_y_path   .. 'ArtCNN_C4F16_SH.glsl',
    y16dn      = art_y_path   .. 'ArtCNN_C4F16_DN.glsl',
    y16ds      = art_y_path   .. 'ArtCNN_C4F16_DS.glsl',
    y8         = art_y_path   .. 'ArtCNN_C4F8.glsl',
    y8ll       = art_y_path   .. 'ArtCNN_C4F8_LL.glsl',
    y8sh       = art_y_path   .. 'ArtCNN_C4F8_SH.glsl',
    y8dn       = art_y_path   .. 'ArtCNN_C4F8_DN.glsl',
    y8ds       = art_y_path   .. 'ArtCNN_C4F8_DS.glsl',
    
    uv32       = art_uv_path  .. 'ArtCNN_C4F32_Chroma.glsl',
    uv32dn     = art_uv_path  .. 'ArtCNN_C4F32_DN_Chroma.glsl',
    uv32ds     = art_uv_path  .. 'ArtCNN_C4F32_DS_Chroma.glsl',
    uv32sh     = art_uv_path  .. 'ArtCNN_C4F32_SH_Chroma.glsl',
    uv16       = art_uv_path  .. 'ArtCNN_C4F16_Chroma.glsl',
    uv16dn     = art_uv_path  .. 'ArtCNN_C4F16_DN_Chroma.glsl',
    uv16ds     = art_uv_path  .. 'ArtCNN_C4F16_DS_Chroma.glsl',
    uv16sh     = art_uv_path  .. 'ArtCNN_C4F16_SH_Chroma.glsl',
    uv8        = art_uv_path  .. 'ArtCNN_C4F8_Chroma.glsl',
    uv8sh      = art_uv_path  .. 'ArtCNN_C4F8_SH_Chroma.glsl',

    yuv32      = art_yuv_path .. 'ArtCNN_C4F32_YCbCr.glsl',
    yuv32dn    = art_yuv_path .. 'ArtCNN_C4F32_DN_YCbCr.glsl',
    yuv32ds    = art_yuv_path .. 'ArtCNN_C4F32_DS_YCbCr.glsl',
    yuv32sh    = art_yuv_path .. 'ArtCNN_C4F32_SH_YCbCr.glsl',
    yuv16      = art_yuv_path .. 'ArtCNN_C4F16_YCbCr.glsl',
    yuv16dn    = art_yuv_path .. 'ArtCNN_C4F16_DN_YCbCr.glsl',
    yuv16ds    = art_yuv_path .. 'ArtCNN_C4F16_DS_YCbCr.glsl',
    yuv16sh    = art_yuv_path .. 'ArtCNN_C4F16_SH_YCbCr.glsl',
    
    yuvr32dn   = art_yuv_path .. 'ArtCNN_R4F32_YCbCr_DN.glsl',
    yuvr32ds   = art_yuv_path .. 'ArtCNN_R4F32_YCbCr_DS.glsl',
    yuvr32     = art_yuv_path .. 'ArtCNN_R4F32_YCbCr.glsl',
}


-- CfL by Artoriuz
-- https://github.com/Artoriuz/glsl-chroma-from-luma-prediction
local cfl_path = shaders_path .. 'cfl/'
local cfl      = {
    b          = cfl_path .. 'CfL_Prediction.glsl',
    l          = cfl_path .. 'CfL_Prediction_Lite.glsl',
    s          = cfl_path .. 'CfL_Prediction_Smooth.glsl',

    fsr        = cfl_path .. 'CfL_Prediction_FSR.glsl',
    fsr_bi     = cfl_path .. 'CfL_Prediction_FSR_Bilinear.glsl',

    ravu_r2    = cfl_path .. 'CfL_Prediction_Ravu_R2.glsl',
    ravu_r2x   = cfl_path .. 'CfL_Prediction_Ravu_R2X.glsl',
    ravu_r3    = cfl_path .. 'CfL_Prediction_Ravu_R3.glsl',
    ravu_r3x   = cfl_path .. 'CfL_Prediction_Ravu_R3X.glsl',

    x          = cfl_path .. 'CfL_Prediction_Test.glsl',
}

-- CuNNy by funnyplanter
-- https://github.com/funnyplanter/CuNNy
local cunny_ds_path   = shaders_path .. 'cunny/ds/'
local cunny_soft_path = shaders_path .. 'cunny/soft/'
local cunny    = {
    dsfaster   = cunny_ds_path  .. 'CuNNy-faster-DS.glsl',
    dsfast     = cunny_ds_path  .. 'CuNNy-fast-DS.glsl',
    ds2x12     = cunny_ds_path  .. 'CuNNy-2x12-DS.glsl',
    ds3x12     = cunny_ds_path  .. 'CuNNy-3x12-DS.glsl',
    ds4x12     = cunny_ds_path  .. 'CuNNy-4x12-DS.glsl',
    ds4x16     = cunny_ds_path  .. 'CuNNy-4x16-DS.glsl',
    ds4x24     = cunny_ds_path  .. 'CuNNy-4x24-DS.glsl',
    ds4x32     = cunny_ds_path  .. 'CuNNy-4x32-DS.glsl',
    ds8x32     = cunny_ds_path  .. 'CuNNy-8x32-DS.glsl',

    sfastest   = cunny_soft_path .. 'CuNNy-veryfast-SOFT.glsl',
    sfaster    = cunny_soft_path .. 'CuNNy-faster-SOFT.glsl',
    sfast      = cunny_soft_path .. 'CuNNy-fast-SOFT.glsl',
    s2x12      = cunny_soft_path .. 'CuNNy-2x12-SOFT.glsl',
    s3x12      = cunny_soft_path .. 'CuNNy-3x12-SOFT.glsl',
    s4x12      = cunny_soft_path .. 'CuNNy-4x12-SOFT.glsl',
    s4x16      = cunny_soft_path .. 'CuNNy-4x16-SOFT.glsl',
    s4x24      = cunny_soft_path .. 'CuNNy-4x24-SOFT.glsl',
    s4x32      = cunny_soft_path .. 'CuNNy-4x32-SOFT.glsl',
}

-- FilmGrain by Haasn
-- https://raw.githubusercontent.com/haasn/gentoo-conf/xor/home/nand/.mpv/shaders/filmgrain.glsl
local grain_path = shaders_path .. 'filmgrain/'
local grain    = {
    g          = grain_path .. 'filmgrain.glsl',
    s          = grain_path .. 'filmgrain-smooth.glsl',
}

-- FSR by Agyild
-- https://gist.github.com/agyild
local fsr_path = shaders_path .. 'fsr/'
local fsr      = {
    full       = fsr_path .. 'FSR.glsl',
    y_easu     = fsr_path .. 'FSR_EASU.glsl',
    y_rcas     = fsr_path .. 'FSR_RCAS.glsl',
    uv_easu    = fsr_path .. 'FSR_EASU_Chroma.glsl',
    uv_rcas    = fsr_path .. 'FSR_RCAS_Chroma.glsl',
    rgb_easu   = fsr_path .. 'FSR_EASU_RGB.glsl',
    rgb_rcas   = fsr_path .. 'FSR_RCAS_RGB.glsl',
}

-- FSRCNNX
-- https://github.com/igv/FSRCNN-TensorFlow
-- https://github.com/HelpSeeker/FSRCNN-TensorFlow/
local fsrcnnx_path = shaders_path .. 'fsrcnnx/'
local fsrcnnx  = {
    r8         = fsrcnnx_path .. 'FSRCNNX_x2_8-0-4-1.glsl',
    r8l        = fsrcnnx_path .. 'FSRCNNX_x2_8-0-4-1_LineArt.glsl',
    r16        = fsrcnnx_path .. 'FSRCNNX_x2_16-0-4-1.glsl',
}
local fsrcnnxd = {
    x16        = fsrcnnx_path .. 'FSRCNNX_x1_16-0-4-1_distort.glsl',
    x16l       = fsrcnnx_path .. 'FSRCNNX_x1_16-0-4-1_anime_distort.glsl',
    r16        = fsrcnnx_path .. 'FSRCNNX_x2_16-0-4-1_distort.glsl',
    r16l       = fsrcnnx_path .. 'FSRCNNX_x2_16-0-4-1_anime_distort.glsl',
}

-- Gaussian Blur by Garamond13
-- https://github.com/garamond13
local g13_path = shaders_path .. 'g13/'
local g13      = {
    blur       = g13_path .. 'gaussianBlur.glsl',
}

-- nlmeans by AN3223
-- https://github.com/AN3223/dotfiles/tree/master/.config/mpv/shaders
local nlmeans_path = shaders_path .. 'nlmeans/'
local nl           = {
    l         = nlmeans_path .. 'nlmeans_light.glsl',
    ls        = nlmeans_path .. 'nlmeans_light_sharpen_only.glsl',
    lsd       = nlmeans_path .. 'nlmeans_light_sharpen_denoise.glsl',
    
    lt        = nlmeans_path .. 'nlmeans_light_temporal.glsl',
    ltsd      = nlmeans_path .. 'nlmeans_light_temporal_sharpen_denoise.glsl',

    means     = nlmeans_path .. 'nlmeans.glsl',
    s         = nlmeans_path .. 'nlmeans_sharpen_only.glsl',
    sd        = nlmeans_path .. 'nlmeans_sharpen_denoise.glsl',
    
    t         = nlmeans_path .. 'nlmeans_temporal.glsl',
    tsd       = nlmeans_path .. 'nlmeans_temporal_sharpen_denoise.glsl',
}

-- NNEDI3 by Bjin
-- https://github.com/bjin/mpv-prescalers
local nnedi_path = shaders_path .. 'nnedi3/'
local nnedi = {
	n16_w4c   = nnedi_path .. 'nnedi3-nns16-win8x4.compute',
	n16_w6c   = nnedi_path .. 'nnedi3-nns16-win8x6.compute',
	n32_w4c   = nnedi_path .. 'nnedi3-nns32-win8x4.compute',
	n32_w6c   = nnedi_path .. 'nnedi3-nns32-win8x6.compute',
	n64_w4c   = nnedi_path .. 'nnedi3-nns64-win8x4.compute',
	n64_w6c   = nnedi_path .. 'nnedi3-nns64-win8x6.compute',
	n128_w4c  = nnedi_path .. 'nnedi3-nns128-win8x4.compute',
	n128_w6c  = nnedi_path .. 'nnedi3-nns128-win8x6.compute',
	n256_w4c  = nnedi_path .. 'nnedi3-nns256-win8x4.compute',
	n256_w6c  = nnedi_path .. 'nnedi3-nns256-win8x6.compute',
	
	n16_w4    = nnedi_path .. 'nnedi3-nns16-win8x4.gather',
	n16_w6    = nnedi_path .. 'nnedi3-nns16-win8x6.gather',
	n32_w4    = nnedi_path .. 'nnedi3-nns32-win8x4.gather',
	n32_w6    = nnedi_path .. 'nnedi3-nns32-win8x6.gather',
	n64_w4    = nnedi_path .. 'nnedi3-nns64-win8x4.gather',
	n64_w6    = nnedi_path .. 'nnedi3-nns64-win8x6.gather',
	n128_w4   = nnedi_path .. 'nnedi3-nns128-win8x4.gather',
	n128_w6   = nnedi_path .. 'nnedi3-nns128-win8x6.gather',
	n256_w4   = nnedi_path .. 'nnedi3-nns256-win8x4.gather',
	n256_w6   = nnedi_path .. 'nnedi3-nns256-win8x6.gather',
}

-- RAVU by Bjin
-- https://github.com/bjin/mpv-prescalers
local ravu_zoom_path = shaders_path .. 'ravu/zoom/'
local ravu_lite_path = shaders_path .. 'ravu/lite/'
local ravu     = {
    lite       = {
        r2c    = ravu_lite_path .. 'ravu-lite-ar-r2.compute',
        r2     = ravu_lite_path .. 'ravu-lite-ar-r2.gather',
        r3c    = ravu_lite_path .. 'ravu-lite-ar-r3.compute',
        r3     = ravu_lite_path .. 'ravu-lite-ar-r3.gather',
        r4c    = ravu_lite_path .. 'ravu-lite-ar-r4.compute',
        r4     = ravu_lite_path .. 'ravu-lite-ar-r4.gather',
    },
    zoom       = {
        r2c    = ravu_zoom_path .. 'ravu-zoom-ar-r2.compute',
        r2     = ravu_zoom_path .. 'ravu-zoom-ar-r2.gather',
        r3c    = ravu_zoom_path .. 'ravu-zoom-ar-r3.compute',
        r3     = ravu_zoom_path .. 'ravu-zoom-ar-r3.gather',

        rgb_r2c = ravu_zoom_path .. 'ravu-zoom-ar-r2-rgb.compute',
        rgb_r3c = ravu_zoom_path .. 'ravu-zoom-ar-r3-rgb.compute',

        yuv_r2c = ravu_zoom_path .. 'ravu-zoom-ar-r2-yuv.compute',
        yuv_r3c = ravu_zoom_path .. 'ravu-zoom-ar-r3-yuv.compute',
    },
}

-- SSimSR/DS by igv
-- https://gist.github.com/igv
local ssim_path = shaders_path .. 'ssim/'
local ssim      = {
    sr          = ssim_path .. 'SSimSuperRes.glsl',
    ds          = ssim_path .. 'SSimDownscaler.glsl',
}



-------------------
--- Shader Sets ---
-------------------
local default_antiring = 0.8 -- For scalers/shaders using libplacebo-based antiring filter

local function default_options()
    local o = {
        ['linear-downscaling'] = 'no', 
        ['scale-antiring']     = default_antiring,
        ['cscale-antiring']    = default_antiring,
        ['dscale-antiring']    = default_antiring,
     }
    if (get_scale() <= 1.1) or not enabled then
        return set_scalers(o, 'ewa_lanczos4sharpest', 'ewa_lanczos4sharpest', 'lanczos')
    else
        return set_scalers(o, 'lanczos', 'lanczos', 'lanczos')
    end
end

local function default_params()
    local scale = get_scale()
    return {
        as_sharpness   = ({[1]=0.40, [2]=0.35, [3]=0.30, [4]=0.40})[minmax_scale(1, 4)],

        blur_radius    = 2,
        blur_sigma     = 0.5,

        fg_intensity   = math.min(0.08, 0.02 + scale / 100),
        fgs_intensity  = math.min(0.08, 0.02 + scale / 100),
        fgs_taps       = 1,

        fsr_pq         = 0,
        fsr_sharpness  = math.max(0.20, 0.60 - scale / 10),

        ravu_antiring  = default_antiring,
        ravu_chroma_ar = default_antiring,
        
        sgsr_UseEdgeDirection = 1,
        sgsr_EdgeThreshold    = 4.0,
        sgsr_EdgeSharpness    = 1.0,
    }
end

--	s[1] = artcnn.y32ds
--  s[1] = cunny.s4x32
--  s[1] = cunny.ds8x32
--  s[1] = ({[1]='',      [2]=aiu.p2x3,     [3]=aiu.p3x3,     [4]=aiu.p4x3,    })[minmax_scale(1, 4)]
--	s[1] = ({[1]='',      [2]=aiu.p2x3s,    [3]=aiu.p3x3s,    [4]=aiu.p4x3s,   })[minmax_scale(1, 4)]
--	s[1] = ({[1]='',      [2]=aiu.l2x3,     [3]=aiu.l3x3,     [4]=aiu.l4x3,    })[minmax_scale(1, 4)]
--	s[1] = ({[1]='',      [2]=aiu.l2x3s,    [3]=aiu.l3x3s,    [4]=aiu.l4x3s,   })[minmax_scale(1, 4)]
--  s[1] = ({[1]='',      [2]=ani.uhdc,     [3]=ani.uhdc,     [4]=ani.sdc,     })[minmax_scale(1, 4)]
--  s[1] = ({[1]='',      [2]=cunny.ds8x32, [3]=cunny.ds8x32, [4]=ani.sdc,     })[minmax_scale(1, 4)]
--  s[1] = ({[1]='',      [2]=cunny.s3x12,  [3]=cunny.s4x16,  [4]=cunny.s4x24,  [5]=cunny.s4x24,  [6]=cunny.s4x24,  [7]=cunny.s4x32  })[minmax_scale(1, 7)]
--  s[1] = ({[1]='',      [2]=cunny.ds3x12, [3]=cunny.ds4x16, [4]=cunny.ds4x24, [5]=cunny.ds4x24, [6]=cunny.ds4x24, [7]=cunny.ds4x32, [8]=cunny.ds8x32 })[minmax_scale(1, 8)]
--  s[1] = ({[1]='',      [2]=cunny.sfaster,[3]=cunny.sfast  ,[4]=cunny.s3x12,  [5]=cunny.s4x12,  [6]=cunny.s4x16,  [7]=cunny.s4x24,  [8]=cunny.s4x32  })[minmax_scale(1, 8)]

local function default_shaders()
    local s = {}


    -- Denoiser
	s[1]  = '' -- nl.lt
    -- Luma Doubler
	s[2]  = ({[1]='',      [2]=aiu.p2x3,     [3]=aiu.p3x3,     [4]=(is_high_fps() and nnedi.n64_w4c or nnedi.n128_w4c )})[minmax_scale(1, 4)]
	-- Luma Scaler
    s[3]  = ravu.zoom.r3c
    -- Luma Sharpener
    s[4]  = '' -- as.luma2
	-- Chroma Scaler
    s[5]  = is_high_fps() and cfl.fsr or cfl.ravu_r3x

	-- RGB Doubler
	s[6]  = aj.hds
	-- RGB Scaler
    s[7]  = ravu.zoom.rgb_r3c
	-- RGB Upscale Enhancer
    s[8]  = '' -- ssim.sr
	-- RGB Downscale Enhancer
    s[9]  = '' -- ssim.ds
	-- RGB Sharpener
    s[10] = as.rgb2

    return s
end

local sets = {}

sets[#sets+1] = function()
    local s, o, p = default_shaders(), default_options(), default_params()
    return { shaders = s, options = set_params(o, p), label = 'Photographic (Default)' }
end

sets[#sets+1] = function()
    local s, o, p = default_shaders(), default_options(), default_params()
    s[2]  = ''
    s[3]  = ''
    s[10] = ''
    return { shaders = s, options = set_params(o, p), label = 'Animated' }
end

sets[#sets+1] = function()
	local s, o, p = default_shaders(), default_options(), default_params()
	s[1] = get_scale() > 3  and nl.lt or nl.l
	return { shaders = s, options = set_params(o, p), label = 'Photographic (Denoised)' }
end



--------------------
--- MPV Commands ---
--------------------
local function show_osd(no_osd, label)
    if no_osd then return end
    mp.osd_message(('%s Shaders Set %d: %s'):format(enabled and '■' or '□', current_index, (label or 'n/a') .. ' [' .. format_status() .. ']'), 6)
end

local function mpv_set_options(options)
    msg.debug('Setting Options:', utils.to_string(options))
    for name, value in pairs(options) do
        mp.commandv('set', name, value)
    end
end

local function mpv_clear_options()
    mpv_set_options(default_options())
end

local function mpv_clear_shaders()
    msg.debug('Clearing Shaders.')
    mp.commandv('change-list', 'glsl-shaders', 'clr', '')
end

local function mpv_set_shaders(shaders)
    --msg.debug(format_status())
    msg.debug('Setting Shaders:', utils.to_string(shaders))
    mp.commandv('change-list', 'glsl-shaders', 'set', table.concat(shaders, ':'))
end

local function clear_shaders(no_osd)
    if not is_initialized() then
        msg.debug('Setting Shaders: skipped - properties not available.')
        return
    end
    local shaders = sets[current_index]()
    show_osd(no_osd, shaders.label)
    if last_shaders == nil then
        msg.debug('Clearing Shaders: skipped - no shader found.')
        return
    end
    last_shaders = nil
--  mpv_clear_options()
    mpv_clear_shaders()
end

local function set_shaders(no_osd)
    if not is_initialized() then
        msg.debug('Setting Shaders: skipped - properties not available.')
        return
    end
    local shaders = sets[current_index]()
    show_osd(no_osd, shaders.label)
    if not enabled then
        msg.debug('Setting Shaders: skipped - disabled.')
        return
    end
    local s, _ = utils.to_string(shaders)
    if last_shaders == s then
        msg.debug('Setting Shaders: skipped - shaders unchanged.')
        return
    end
    last_shaders = s
    mpv_set_options(shaders.options)
    mpv_set_shaders(shaders.shaders)
end



--------------------------
--- Observers & Events ---
--------------------------
local function set_default_index()
    if not opts.auto_switch then return end
    local path = mp.get_property_native('path', ''):lower()
    current_index = opts.default_index
    if opts.preset_4_enabled and path:find(opts.preset_4_path) ~= nil then current_index = opts.preset_4_index end
    if opts.preset_3_enabled and path:find(opts.preset_3_path) ~= nil then current_index = opts.preset_3_index end
    if opts.preset_2_enabled and path:find(opts.preset_2_path) ~= nil then current_index = opts.preset_2_index end
    if opts.preset_1_enabled and path:find(opts.preset_1_path) ~= nil then current_index = opts.preset_1_index end
    if opts.preset_rgb_enabled    and is_rgb()      then current_index = opts.preset_rgb_index    end
    if opts.preset_lowfps_enabled and is_low_fps()  then current_index = opts.preset_lowfps_index end
    if opts.preset_hifps_enabled  and is_high_fps() then current_index = opts.preset_hifps_index  end
    msg.debug("Default Index:", current_index)
end

local timer = mp.add_timeout(opts.set_timer, function() set_shaders(true) end)
timer:kill()
local firstrun = true
local function observe_prop(k, v)
    -- msg.debug(k, props[k], '->', utils.to_string(v))
    props[k] = v or -1

    if is_initialized() then
        if firstrun then set_default_index(); firstrun = false end
        msg.debug('Resetting Timer')
        timer:kill()
        timer:resume()
    end
end


local function start()
    reset()
    firstrun = true
    for prop, _ in pairs(props) do
        mp.observe_property(prop, 'native', observe_prop)
    end
end
mp.register_event('file-loaded', start)



----------------
--- Bindings ---
----------------
local function cycle_set_up(no_osd)
    msg.debug('Shader - Up:', current_index)
    if not is_initialized() then return end
    current_index = (current_index % #sets) + 1
    set_shaders(no_osd)
end

local function cycle_set_dn(no_osd)
    msg.debug('Shader - Down:', current_index)
    if not is_initialized() then return end
    current_index = ((current_index - 2) % #sets) + 1
    set_shaders(no_osd)
end

local function toggle_set(no_osd)
    msg.debug('Shader - Toggling:', current_index)
    if not is_initialized() then return end
    enabled = not enabled
    --set_default_index()
    if enabled then set_shaders(no_osd) else clear_shaders(no_osd) end
end

local function enable_set(no_osd)
    msg.debug('Shader - Enabling:', current_index)
    if not is_initialized() then return end
    enabled = true
    --set_default_index()
    set_shaders(no_osd)
end

local function disable_set(no_osd)
    msg.debug('Shader - Disabling:', current_index)
    if not is_initialized() then return end
    enabled = false
    clear_shaders(no_osd)
end

local function show_set(no_osd)
    msg.debug('Shader - Showing:', current_index)
    if not is_initialized() then return end
    show_osd(no_osd, sets[current_index]().label)
end

mp.register_script_message('Shaders-cycle+',  function(no_osd) cycle_set_up(no_osd == 'yes') end)
mp.register_script_message('Shaders-cycle-',  function(no_osd) cycle_set_dn(no_osd == 'yes') end)
mp.register_script_message('Shaders-toggle',  function(no_osd) toggle_set(no_osd   == 'yes') end)
mp.register_script_message('Shaders-enable',  function(no_osd) enable_set(no_osd   == 'yes') end)
mp.register_script_message('Shaders-disable', function(no_osd) disable_set(no_osd  == 'yes') end)
mp.register_script_message('Shaders-show',    function(no_osd) show_set(no_osd     == 'yes') end)
