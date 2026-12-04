--[[----------––––––––––----------––––––––––----------––––––--
@description: MuPatch 管理（原生集成）——运行状态 / Boot 补丁器 / 模块管理
@author: 慕环 MuHuan
@protocol: GNU GENERAL PUBLIC LICENSE (Version 3, 29 June 2007)
----------––––––––––----------––––––––––----------––––––––––]]
require "import"

import "android.content.res.Configuration"
import "android.os.Build"
import "android.text.InputType"
import "android.view.WindowManager"
import "android.widget.EditText"
import "android.widget.ImageView"
import "android.widget.LinearLayout"
import "android.widget.ScrollView"
import "android.widget.TextView"
import "android.widget.Toast"
import "android.widget.Switch"
import "java.io.File"
import "java.io.FileOutputStream"

-- ============ 配置 ============

local APP_DATA = "/data/user/" .. activity.getUserId() .. "/" .. activity.getPackageName()
local WORK_DIR = "/data/local/tmp/muhuan_mupatch"
local DOWNLOAD = "/storage/emulated/" .. activity.getUserId() .. "/Download"

-- ============ 主题（沿用星环昼夜配色习惯） ============

local function roamNightLayoutBasicColor()
  foreground_text_color = 0xFFFFFFFF
  background_color_primary = 0xFF202124
  image_color_filter = foreground_text_color
  CardColor = 0xFF333333
  activity.getWindow().setNavigationBarColor(0xFF202124)
  activity.getWindow().addFlags(WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS).setStatusBarColor(0xFF202124)
end

local function roamLightLayoutBasicColor()
  foreground_text_color = 0xFF202124
  background_color_primary = 0xFFF2F1F6
  image_color_filter = foreground_text_color
  CardColor = 0xFFFFFFFF
  activity.getWindow().setNavigationBarColor(0xFFF2F1F6)
  activity.getWindow().addFlags(WindowManager.LayoutParams.FLAG_DRAWS_SYSTEM_BAR_BACKGROUNDS).setStatusBarColor(0xFFF2F1F6)
end

if io.open(APP_DATA .. "/app_feature/force_enable_nightui") then
  roamNightLayoutBasicColor()
else
  local f = io.open(APP_DATA .. "/app_feature/force_enable_lightui")
  if f then
    f:close()
    roamLightLayoutBasicColor()
  else
    if Build.VERSION.SDK_INT >= 24 then
      local config = activity.getResources().getConfiguration()
      if (config.uiMode & Configuration.UI_MODE_NIGHT_MASK) == Configuration.UI_MODE_NIGHT_YES then
        roamNightLayoutBasicColor()
       else
        roamLightLayoutBasicColor()
      end
     else
      roamLightLayoutBasicColor()
    end
  end
end

-- ============ 工具函数 ============

local function toast(msg)
  Toast.makeText(activity, tostring(msg), Toast.LENGTH_SHORT).show()
end

-- 以 root 执行命令并取回输出（同步）
local function runSu(cmd)
  local f = io.popen("su -c \"" .. cmd .. "\" 2>&1")
  if f == nil then return nil, "无法启动 su" end
  local out = f:read("*a")
  f:close()
  return out
end

-- 释放 assets/mupatch 到应用私有目录
local function releaseAssets()
  local names = { "kptools", "mupd", "busybox", "bootctl", "kpimg",
    "boot_patch.sh", "boot_unpatch.sh", "util_functions.sh" }
  local outDir = File(APP_DATA .. "/files/mupatch")
  outDir.mkdirs()
  for _, name in ipairs(names) do
    local inp = activity.getAssets().open("mupatch/" .. name)
    local fos = FileOutputStream(File(outDir, name))
    inp.transferTo(fos)
    fos.close()
    inp.close()
  end
  return APP_DATA .. "/files/mupatch"
end

-- ============ 状态检测 ============

local suOk = false
local kpVersion = nil      -- 随包 kpimg 的版本（离线解出，不代表已刷入）
local kpRunning = false    -- 内核补丁是否真的在跑（看 mupd 进程）
local mupInstalled = false -- /data/adb/mup 是否已初始化

local function refreshStatus()
  suOk = false
  kpVersion = nil
  kpRunning = false
  mupInstalled = false
  local out = runSu("id -u")
  if out and out:match("^0") then suOk = true end
  if suOk then
    -- 版本：直接读随包 kpimg 的头部信息（kptools -l -k）
    local v = runSu(WORK_DIR .. "/kptools -l -k " .. WORK_DIR .. "/kpimg 2>/dev/null | grep -E '^version='")
    if v then
      local ver = v:match("version=(%S+)")
      if ver then kpVersion = "kpimg " .. ver end
    end
    -- 运行态：能刷入成功后内核会在开机时拉起 mupd 守护进程
    local p = runSu("pidof mupd 2>/dev/null")
    if p and p:match("%d") then kpRunning = true end
    local chk = runSu("test -d /data/adb/mup && echo yes")
    if chk and chk:find("yes") then mupInstalled = true end
  end
end

local function statusLine()
  return (suOk and "[√] root 可用" or "[×] 无 root（补丁与模块功能需要）") ..
    (kpRunning and "\n[√] MuPatch 内核补丁运行中" or "\n[×] 内核未刷入 MuPatch 补丁") ..
    (kpVersion and ("\n    └ 随包内核镜像 " .. kpVersion) or "") ..
    (mupInstalled and "\n[√] 运行环境已安装（/data/adb/mup）" or "\n[－] 运行环境未安装")
end

-- ============ 界面 ============

local layout = {
  LinearLayout,
  orientation = "vertical",
  layout_width = "fill",
  layout_height = "fill",
  backgroundColor = background_color_primary,
  fitsSystemWindows = true,
  {
    LinearLayout,
    orientation = "horizontal",
    layout_width = "fill",
    layout_height = "60dp",
    {
      ImageView,
      src = "../images/back_images.png",
      layout_width = "40dp",
      layout_height = "40dp",
      ColorFilter = image_color_filter,
      scaleType = "fitXY",
      layout_marginLeft = "12dp",
      layout_gravity = "center|left",
      OnTouchListener = {
        onTouch = function(view, event)
          activity.finish()
        end
      },
    },
    {
      TextView,
      text = "MuPatch 管理",
      textSize = "19dp",
      textColor = foreground_text_color,
      textStyle = "bold",
      layout_gravity = "center",
      layout_marginLeft = "12dp",
    },
  },
  {
    ScrollView,
    layout_width = "fill",
    layout_height = "fill",
    {
      LinearLayout,
      orientation = "vertical",
      layout_width = "fill",
      layout_height = "wrap",
      id = "content_root",
      paddingTop = "10dp",
      paddingBottom = "30dp",
    },
  },
}

activity.setContentView(loadlayout(layout))

local function newTextView(text, size, extraMargin, color)
  return loadlayout({
    TextView,
    text = text,
    textSize = size or "14dp",
    textColor = color or foreground_text_color,
    layout_width = "fill",
    layout_height = "wrap",
    layout_marginLeft = "20dp",
    layout_marginRight = "20dp",
    layout_marginTop = extraMargin or "8dp",
  })
end

-- 释放 assets/mupatch 到应用私有目录（函数体在上方）

local function newButton(text, onClick)
  return loadlayout({
    Button,
    text = text,
    layout_width = "fill",
    layout_height = "48dp",
    layout_marginLeft = "20dp",
    layout_marginRight = "20dp",
    layout_marginTop = "10dp",
    textSize = "14dp",
    textColor = background_color_primary,
    onClick = onClick,
  })
end

local function newInput(hint)
  return loadlayout({
    EditText,
    hint = hint,
    layout_width = "fill",
    layout_height = "wrap",
    layout_marginLeft = "20dp",
    layout_marginRight = "20dp",
    layout_marginTop = "6dp",
    textSize = "14dp",
    textColor = foreground_text_color,
    textColorHint = image_color_filter,
    singleLine = true,
  })
end

-- ============ 状态卡片 ============

status_text = newTextView("正在检测…", "13dp", "14dp", image_color_filter)
content_root.addView(newTextView("环境状态", "16dp", "14dp"))
content_root.addView(status_text)

-- ============ Boot 补丁器卡片 ============

content_root.addView(newTextView("Boot 镜像补丁器", "16dp", "22dp"))
content_root.addView(newTextView(
  "把要补丁的 boot.img（或 init_boot.img / vendor_boot.img）放到手机「Download」目录，输入超级密钥后点「开始补丁」。产出 new-boot.img 会放回 Download，用 fastboot 手动刷入。",
  "12dp", "4dp", image_color_filter))

superkey_input = newInput("超级密钥 SuperKey（自行设定，牢记）")
superkey_input.setInputType(InputType.TYPE_CLASS_TEXT)
content_root.addView(superkey_input)

img_list_root = loadlayout({
  LinearLayout,
  orientation = "vertical",
  layout_width = "fill",
  layout_height = "wrap",
  layout_marginLeft = "16dp",
  layout_marginRight = "16dp",
})
content_root.addView(newTextView("选择镜像（点击选择）：", "13dp", "12dp"))
content_root.addView(img_list_root)

local selectedImg = nil

local function refreshImgList()
  img_list_root.removeAllViews()
  selectedImg = nil
  local ok, entries = pcall(function()
    local t = {}
    local f = io.popen("ls " .. DOWNLOAD .. "/*.img 2>/dev/null")
    if f then
      for line in f:lines() do t[#t + 1] = line end
      f:close()
    end
    return t
  end)
  if not ok or #entries == 0 then
    img_list_root.addView(newTextView("Download 目录未找到 .img 文件", "12dp", "4dp", image_color_filter))
    return
  end
  for _, path in ipairs(entries) do
    local name = path:match("[^/]+$")
    local btn = loadlayout({
      Button,
      text = name,
      layout_width = "fill",
      layout_height = "44dp",
      textSize = "13dp",
      onClick = function(v)
        selectedImg = path
        toast("已选择：" .. name)
        v.setText("√ " .. name)
        -- 重置其他按钮文本
        for i = 0, img_list_root.getChildCount() - 1 do
          local c = img_list_root.getChildAt(i)
          if c ~= v and tostring(c.getText()):find("^√ ") then
            c.setText(tostring(c.getText()):gsub("^√ ", ""))
          end
        end
      end,
    })
    img_list_root.addView(btn)
  end
end

local log_text
patch_log = newTextView("补丁日志：", "12dp", "14dp", image_color_filter)
content_root.addView(patch_log)

content_root.addView(newButton("开始补丁", function()
  local key = tostring(superkey_input.getText())
  if #key < 3 then toast("超级密钥至少 3 个字符"); return end
  if not suOk then toast("需要 root（su）权限才能补丁"); return end
  if not selectedImg then toast("请先选择一个镜像文件"); return end
  patch_log.setText("正在准备工具链…")
  local src = releaseAssets()
  runSu("rm -rf " .. WORK_DIR .. " && mkdir -p " .. WORK_DIR ..
    " && cp -f " .. src .. "/* " .. WORK_DIR .. "/ && chmod -R 755 " .. WORK_DIR)
  patch_log.setText("正在补丁（10-30 秒，请勿离开页面）…")
  local out = runSu("cd " .. WORK_DIR .. " && sh boot_patch.sh '" .. key .. "' '" .. selectedImg .. "'")
  if out then
    patch_log.setText(out)
  else
    patch_log.setText("补丁命令执行失败")
  end
  -- 产出放回 Download
  runSu("test -f " .. WORK_DIR .. "/new-boot.img && cp -f " .. WORK_DIR ..
    "/new-boot.img " .. DOWNLOAD .. "/new-boot.img")
  local done = runSu("test -f " .. DOWNLOAD .. "/new-boot.img && echo ok")
  if done and done:find("ok") then
    patch_log.setText((out or "") ..
      "\n\n✔ 完成！new-boot.img 已放到 Download。\n刷入：fastboot flash boot new-boot.img\n刷入后重启，回到本页「安装 / 更新运行环境」，模块才会生效。")
  end
  refreshStatus()
  status_text.setText(statusLine())
end, true))

content_root.addView(newButton("清除工作目录", function()
  runSu("rm -rf " .. WORK_DIR)
  toast("已清除")
end))

-- ============ 运行环境安装卡片 ============

content_root.addView(newTextView("运行环境", "16dp", "22dp"))
content_root.addView(newTextView(
  "安装后会在 /data/adb 下建立 MuPatch 运行环境：守护进程 mupd、busybox、模块配置目录。" ..
  "刷入补丁内核后重启，内核会自动拉起 mupd，模块才会挂载。",
  "12dp", "4dp", image_color_filter))

content_root.addView(newButton("安装 / 更新运行环境", function()
  if not suOk then toast("需要 root（su）权限"); return end
  local src = releaseAssets()
  local script =
    "set -e; " ..
    "mkdir -p /data/adb/mup/bin /data/adb/mup/log /data/adb/mup/module_configs; " ..
    "cp -f " .. src .. "/mupd /data/adb/mupd; " ..
    "chmod 755 /data/adb/mupd; " ..
    "cp -f " .. src .. "/busybox /data/adb/mup/bin/busybox; " ..
    "chmod 755 /data/adb/mup/bin/busybox; " ..
    "cp -f " .. src .. "/kptools /data/adb/mup/bin/kptools; " ..
    "chmod 755 /data/adb/mup/bin/kptools; " ..
    "[ -f /data/adb/mup/package_config ] || : > /data/adb/mup/package_config; " ..
    "[ -f /data/adb/mup/su_path ] || : > /data/adb/mup/su_path; " ..
    "echo installed"
  local out = runSu(script)
  if out and out:find("installed") then
    toast("运行环境已安装")
  else
    toast("安装失败：" .. tostring(out))
  end
  refreshStatus()
  status_text.setText(statusLine())
end))

-- ============ 模块管理卡片 ============

content_root.addView(newTextView("模块管理（需已刷入 MuPatch 补丁内核）", "16dp", "22dp"))
module_root = loadlayout({
  LinearLayout,
  orientation = "vertical",
  layout_width = "fill",
  layout_height = "wrap",
  layout_marginLeft = "16dp",
  layout_marginRight = "16dp",
})
content_root.addView(module_root)

local function refreshModules()
  module_root.removeAllViews()
  if not kpRunning then
    module_root.addView(newTextView("内核未刷入 MuPatch 补丁，模块功能不可用", "12dp", "4dp", image_color_filter))
    return
  end
  local out = runSu("ls /data/adb/modules 2>/dev/null")
  local mods = {}
  if out then
    for line in out:gmatch("[^\r\n]+") do
      if #line > 0 then mods[#mods + 1] = line end
    end
  end
  if #mods == 0 then
    module_root.addView(newTextView("未安装任何模块", "12dp", "4dp", image_color_filter))
    return
  end
  for _, id in ipairs(mods) do
    local row = loadlayout({
      LinearLayout,
      orientation = "horizontal",
      layout_width = "fill",
      layout_height = "48dp",
      {
        TextView,
        text = id,
        textSize = "14dp",
        textColor = foreground_text_color,
        layout_gravity = "center|left",
        layout_weight = 1,
        layout_marginLeft = "4dp",
      },
      {
        Switch,
        layout_width = "wrap",
        layout_height = "wrap",
        layout_gravity = "center|right",
      },
      {
        Button,
        text = "删除",
        layout_width = "wrap",
        layout_height = "40dp",
        textSize = "12dp",
        layout_gravity = "center|right",
        onClick = function()
          runSu("rm -rf /data/adb/modules/" .. id)
          toast("已删除：" .. id)
          refreshModules()
        end,
      },
    })
    -- 初始开关状态：disable 文件存在 = 停用；先设状态再挂监听，避免误触发
    local dis = runSu("test -f /data/adb/modules/" .. id .. "/disable && echo off")
    local sw
    for i = 0, row.getChildCount() - 1 do
      local c = row.getChildAt(i)
      pcall(function()
        if tostring(c.getClass().getSimpleName()):find("Switch") then sw = c end
      end)
    end
    if sw then
      sw.setChecked(not (dis and dis:find("off")))
      sw.setOnCheckedChangeListener({
        onCheckedChanged = function(v, checked)
          if checked then
            runSu("rm -f /data/adb/modules/" .. id .. "/disable && touch /data/adb/modules/" .. id .. "/enable")
           else
            runSu("rm -f /data/adb/modules/" .. id .. "/enable && touch /data/adb/modules/" .. id .. "/disable")
          end
          toast(id .. (checked and " 已启用（重启生效）" or " 已停用（重启生效）"))
        end
      })
    end
    module_root.addView(row)
  end
end

-- ============ 启动 ============

local ok, err = pcall(function()
  local src = releaseAssets()
  runSu("rm -rf " .. WORK_DIR .. " && mkdir -p " .. WORK_DIR .. " && cp -f " .. src .. "/* " .. WORK_DIR .. "/ && chmod -R 755 " .. WORK_DIR)
end)
if not ok then
  -- 无 root 时不阻塞页面，仅状态显示
end

refreshStatus()
status_text.setText(statusLine())

refreshImgList()
refreshModules()
