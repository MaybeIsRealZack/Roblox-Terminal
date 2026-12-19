--[[
    Windows 11 命令提示字元（Windows Terminal 1.25 + cmd.exe）介面還原
    ------------------------------------------------------------------
    以 Roblox ScreenGui 製作的 Windows Terminal 視窗：
      · 標題列 / 分頁 / 最小化 / 最大化 / 關閉 / 下拉設定檔功能表
      · 可拖曳、雙擊最大化、邊緣拖曳調整大小、Aero Snap 預覽
      · 自訂字型（Cascadia Mono + Selawik Regular／Semibold）與逐格文字排版
      · 長條游標閃爍、失焦空心游標、滑鼠滾輪回捲
      · 自繪捲軸（細線、懸停加粗、拖曳）、拖曳選取文字、右鍵複製／貼上、
        Ctrl+C 複製選取、Esc 取消選取、多行貼上佇列
      · 底部拖曳調整高度時既有文字固定不動，新輸出往下填入空白列
      · 虛擬 cmd.exe：dir / cd / type / tree / copy / xcopy / move / ren / del /
        mkdir / rd / attrib / find / findstr / ping /
        tasklist / set / path / prompt / color / title / date / time / chcp ...
      · 虛擬檔案系統：啟動時快照 game 的 Dex Explorer 風格執行個體樹（僅操作快照）
      · 命令歷史（↑↓）、Tab 補齊、Ctrl+C、多分頁各自獨立 session
    使用：loadstring(game:HttpGet("<本檔的原始碼 URL>"))()
    本機：run_executor_file("ZackScript/win11-cmd.lua")
]]

local Players = game:GetService("Players")
local RunService = game:GetService("RunService")
local UserInputService = game:GetService("UserInputService")
local TweenService = game:GetService("TweenService")

local GUI_NAME = "Win11CmdWindow"

-- 清理前一次執行留下的實例與連線
if type(getgenv) == "function" then
    local oldCleanup = getgenv().__WIN11CMD_CLEANUP
    if type(oldCleanup) == "function" then
        pcall(oldCleanup)
    end
    getgenv().__WIN11CMD_CLEANUP = nil
end
do
    local container = (gethui and gethui()) or game:GetService("CoreGui")
    local old = container:FindFirstChild(GUI_NAME)
    if old then old:Destroy() end
    local pg = Players.LocalPlayer and Players.LocalPlayer:FindFirstChild("PlayerGui")
    if pg then
        local old2 = pg:FindFirstChild(GUI_NAME)
        if old2 then old2:Destroy() end
    end
end

--==========================================================================
-- 基本設定（基準像素，實測自 Windows Terminal 1.25 @1920×1080 100% 縮放）
--==========================================================================
local WIN_W, WIN_H = 1115, 628
local MIN_WIN_W, MIN_WIN_H = 520, 320
local TITLEBAR_H = 40
local BODY_TOP = 41
local CELL_W, ROW_H = 9, 19
local PAD_L, PAD_T, PAD_R, PAD_B = 8, 8, 8, 8
local TEXT_SIZE = 21
local MAX_TABS = 7
local SCROLLBACK_MAX = 1500
local DEFAULT_TAB_TITLE = "命令提示字元"

-- Campbell 色彩配置（Windows Terminal 預設）
local PALETTE = {
    [0] = Color3.fromRGB(12, 12, 12),
    [1] = Color3.fromRGB(0, 55, 218),
    [2] = Color3.fromRGB(19, 161, 14),
    [3] = Color3.fromRGB(58, 150, 221),
    [4] = Color3.fromRGB(197, 15, 31),
    [5] = Color3.fromRGB(136, 23, 152),
    [6] = Color3.fromRGB(193, 156, 0),
    [7] = Color3.fromRGB(204, 204, 204),
    [8] = Color3.fromRGB(118, 118, 118),
    [9] = Color3.fromRGB(59, 120, 255),
    [10] = Color3.fromRGB(22, 198, 12),
    [11] = Color3.fromRGB(97, 214, 214),
    [12] = Color3.fromRGB(231, 72, 86),
    [13] = Color3.fromRGB(180, 0, 158),
    [14] = Color3.fromRGB(249, 241, 165),
    [15] = Color3.fromRGB(242, 242, 242),
}

local C = {
    bg = PALETTE[0],
    titlebar = Color3.fromRGB(46, 46, 46),
    line = Color3.fromRGB(41, 41, 41),
    border = Color3.fromRGB(57, 57, 57),
    borderDim = Color3.fromRGB(51, 51, 51),
    fg = PALETTE[7],
    tabText = Color3.fromRGB(255, 255, 255),
    tabTextInactive = Color3.fromRGB(176, 176, 176),
    icon = Color3.fromRGB(245, 245, 245),
    iconDim = Color3.fromRGB(225, 225, 225),
    sep = Color3.fromRGB(61, 61, 61),
    hover = Color3.fromRGB(58, 58, 58),
    press = Color3.fromRGB(50, 50, 50),
    closeHover = Color3.fromRGB(196, 43, 28),
    closePress = Color3.fromRGB(160, 34, 22),
    cursor = Color3.fromRGB(243, 243, 243),
    tabCloseHover = Color3.fromRGB(47, 47, 47),
    tabHoverInactive = Color3.fromRGB(56, 56, 56),
    menuBg = Color3.fromRGB(43, 43, 43),
    menuHover = Color3.fromRGB(64, 64, 64),
    menuStroke = Color3.fromRGB(58, 58, 58),
    menuText = Color3.fromRGB(255, 255, 255),
    chipBg = Color3.fromRGB(32, 32, 32),
    chipHover = Color3.fromRGB(44, 44, 44),
    accent = Color3.fromRGB(96, 205, 255),
    white = Color3.fromRGB(255, 255, 255),
}

--==========================================================================
-- 執行期資產：內嵌 PNG／Selawik 字型（base64）＋本機字型資料夾
-- 以 loadstring(game:HttpGet(...))() 遠端執行時，內嵌的圖集／選單圖示／
-- 捲軸箭頭／壓克力雜訊 PNG 與 Selawik 字型會自動寫入執行器工作區
-- （win11-cmd/fonts/）後以 getcustomasset 載入；若工作區已有
-- ZackScript/fonts/ 或 fonts/ 的檔案則優先沿用。
--==========================================================================
local getAssetUrl = (function()
    --[[
    Selawik 1.01 內嵌字型（selawk.ttf、selawksb.ttf）授權文字：
    Copyright 2015, Microsoft Corporation (www.microsoft.com), with Reserved Font Name Selawik.  All Rights Reserved.  Selawik is a trademark of Microsoft Corporation in the United States and/or other countries.

    This Font Software is licensed under the SIL Open Font License, Version 1.1.
    This license is copied below, and is also available with a FAQ at:
    http://scripts.sil.org/OFL

    -----------------------------------------------------------
    SIL OPEN FONT LICENSE Version 1.1 - 26 February 2007
    -----------------------------------------------------------
    PREAMBLE
    The goals of the Open Font License (OFL) are to stimulate worldwide
    development of collaborative font projects, to support the font creation
    efforts of academic and linguistic communities, and to provide a free and
    open framework in which fonts may be shared and improved in partnership
    with others.

    The OFL allows the licensed fonts to be used, studied, modified and
    redistributed freely as long as they are not sold by themselves. The
    fonts, including any derivative works, can be bundled, embedded,
    redistributed and/or sold with any software provided that any reserved
    names are not used by derivative works. The fonts and derivatives,
    however, cannot be released under any other type of license. The
    requirement for fonts to remain under this license does not apply
    to any document created using the fonts or their derivatives.

    DEFINITIONS
    "Font Software" refers to the set of files released by the Copyright
    Holder(s) under this license and clearly marked as such. This may
    include source files, build scripts and documentation.

    "Reserved Font Name" refers to any names specified as such after the
    copyright statement(s).

    "Original Version" refers to the collection of Font Software components as
    distributed by the Copyright Holder(s).

    "Modified Version" refers to any derivative made by adding to, deleting,
    or substituting -- in part or in whole -- any of the components of the
    Original Version, by changing formats or by porting the Font Software to a
    new environment.

    "Author" refers to any designer, engineer, programmer, technical
    writer or other person who contributed to the Font Software.

    PERMISSION & CONDITIONS
    Permission is hereby granted, free of charge, to any person obtaining
    a copy of the Font Software, to use, study, copy, merge, embed, modify,
    redistribute, and sell modified and unmodified copies of the Font
    Software, subject to the following conditions:

    1) Neither the Font Software nor any of its individual components,
    in Original or Modified Versions, may be sold by itself.

    2) Original or Modified Versions of the Font Software may be bundled,
    redistributed and/or sold with any software, provided that each copy
    contains the above copyright notice and this license. These can be
    included either as stand-alone text files, human-readable headers or
    in the appropriate machine-readable metadata fields within text or
    binary files as long as those fields can be easily viewed by the user.

    3) No Modified Version of the Font Software may use the Reserved Font
    Name(s) unless explicit written permission is granted by the corresponding
    Copyright Holder. This restriction only applies to the primary font name as
    presented to the users.

    4) The name(s) of the Copyright Holder(s) or the Author(s) of the Font
    Software shall not be used to promote, endorse or advertise any
    Modified Version, except to acknowledge the contribution(s) of the
    Copyright Holder(s) and the Author(s) or with their explicit written
    permission.

    5) The Font Software, modified or unmodified, in part or in whole,
    must be distributed entirely under this license, and must not be
    distributed under any other license. The requirement for fonts to
    remain under this license does not apply to any document created
    using the Font Software.

    TERMINATION
    This license becomes null and void if any of the above conditions are
    not met.

    DISCLAIMER
    THE FONT SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND,
    EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO ANY WARRANTIES OF
    MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT
    OF COPYRIGHT, PATENT, TRADEMARK, OR OTHER RIGHT. IN NO EVENT SHALL THE
    COPYRIGHT HOLDER BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY,
    INCLUDING ANY GENERAL, SPECIAL, INDIRECT, INCIDENTAL, OR CONSEQUENTIAL
    DAMAGES, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING
    FROM, OUT OF THE USE OR INABILITY TO USE THE FONT SOFTWARE OR FROM
    OTHER DEALINGS IN THE FONT SOFTWARE.
    ]]
    local EMBEDDED_ASSETS = {
        ["acrylic_noise.png"] = [==[
iVBORw0KGgoAAAANSUhEUgAAAEAAAABACAIAAAAlC+aJAAAHeUlEQVR42n2aW3bcOAxEuR7bife/u1EMTfXtW5D14dNRJIp4FQoA
z5+f6+vra/5+f3/P778/1+fnZ/5r/ua6npz/vR778/91/XNuzvMfHx/XP+f+PJb185X87p3MnY+fi1+/fs+y13Xme9fT11p5+bqZ
pefRbGsu/jNCfv5cFDtf4srcbp4ZCSMnl8ozc4diXH+PdiNNSK/ZHDUXMfiWTMFrbmZzef26Ez3K4PGISJvFz5M+5huzXCyYO1Ek
VSItyN/m5l9ceTJ6iSKiAm4mD0SG6+ZpF2+l8nc8XktTQi5FvWQTVPNsaH6MpqT71gt9+6z+nd3Q3PkbGSaOZRaKzd3k2/QBWoB7
5aclPwW+rjNhTueWOmXKDuXrdb6YtwJErZ1sSOLxTltgNjne+EKhqCSgRgftAI03C7ueoj97mhdbI5+4aCJ5Qb4160QeCzDWEDwz
gBRnDUfjV42zcQbiicBawse8eoYLngYQxeIsQc9rtxbkyxnyX9l39iEbyp7ZtDwiCfcfjDIBZ+lBg7lJHSeS+CUJw5QUh+G3s6fx
AXmO4I6WkRi3BWQjvklvafyiA4zAvC/YocsxIWZxhr7ULDvzQ7cActk4q3BgIkSKDyaMGORFXLa1yFSleJOySC4YwTcKUUm0r3gB
kb5xZiV87R7KKjQswYM7lltSEXMdJYsYpM0idQoWiP3Ka8y44Y7cR4KNNmG64AMJ35cFEkw08QhDUikfIKWZHyO8cFYJWGAlgtAI
IWxgBhhJDh2G6DmfCYbqfUGBcEM/BAnxk/Ze5bWVWQn0T1jNeOHgSSd5RptqDpGzTn9Cm44fScLXiTGC1BeVkH2VekSb83k6GLnX
LB0GLjBY5elwivUIfXSwSHXyi5ZdqRtXJDds8szaqr/NyBENY6GzUhXR+H9ciPR1DS8BKyGiiQqBT+qnUuk2BDRCkGyuLUURh++I
8MyPIWeNP71F8eeuJJssMNiegr7ZVEjxzUbXirbzVAdlU0AaTQxci6vc0zrMLW03rvCWiRXmeTNUT+6h2pIPNNVR94Fu0HwsmW4t
MOjGZ0UJUYZEvYradmKxBjEU4qZYuvo6AlwuK2sc7YblmHbcQUyyQJyhChJCCsEm4XRulT6tgiDYIQLIlaVghrv4T+9m9jF6VV3b
8ZBQUVH/C1REwtNUlGk8brrySuH3ykzl9yIRcffsvlmZoiiJ8s4DaV82eaLRGXNphHBztAkLf/LQJ+CKBbqAZFIn6YwkRzw5vQOl
jy7NKJsSKptt5AXMZcQ39n3VHo3AUbRag6dRPD6TqMom2kmE8Xkr30sTe/i58iubZSsEifk29B11W1MZSoBcyi+qgxUMbcm1U8+i
VFn1qX5KhXkaXNccrtys/TW2dMJOsAqI2QTofCqOrE7wWyLjzrp/GM9jp4CQrLyT6mxl0ao0eqOqLdW+ppaPYqI7PMpfnaeb/VJh
GgWsrTGuwByqEFJV+NbYWlsPa7nU1VlrN3GZXkOzg3U3WoSMSK+/UCgPtRpkUwlAO6hN0q3ZPKP5SveSaXPVKo3RNwpxsKNeedME
dbCJg2rsMDGpIdDhMTmhNahv0RRz83RzfO3trMIEy7p3sBZ3QpvGjJ5rdI9MjdqzzoK6HauW4PfPJbIVHqF01qu1eGw9NHiskHAL
IPYmU/Q0twdn/bG1TFvLMbqcOHyzia4W765E9y67H0GlyhRynjysyfYqXjeA1Y1kjz6jE0p7nsbRQkmt26lDg36Zbq3RdF+9wNSx
6phkkvkadHdDvHff/vo03ehmeucQkosevndjgvM1lQrnaRarFsNT/TUb4oBD5FF0rctRAg4bmyxUKLyORJx1W0/VvWpWWiyNGuEV
28O/kKKecbBmak9L8/wwsfVQZC2CyH5T3XWLU4UR40/QFF9iX1VdKUFZsOT0ePnpsAc9StVTaoZ1LtbHbfpYRCfstdJq9n66JSHu
obDuAXC3KnpGphbiUw5Rl/uXtt8bjK7TdjbJevb4VOCnndqnpjoQxw1CmOUnaqwT0OggZz0UsrJfVdzd7usRpRIwH6Cjr6esRATF
W190ulGI05GuSIJ0ajayqNV8pGGn4YgOrOMO3Qam2EdMgSmjhw7CdfreU4+oUzgbGXJFHXHQxEhTn3n3yLe6etKZgB718V3CImmS
6p7AZZPFhmAavGn5oe8mSXFOuELe2jgRAuY41GqHPCmvE1lQGaAZ5u1CPNBGlTRdY3SyR6QhWvPeLuie2r30K/VJ2aJ8tRb7TARP
q2jS0cy505xQn0c+Iza5kzpCTRm6fuBuzy/HUxo32HUjRhHmwwu69Inf09Sq1gVNSjI6XvJmAY2lKBW3nvdb62yoNMdmqdmjyO77
9qG/9YTSEYNYm+lPmU6HCUOANS3vIVpPpsV/lBbXE2s3jKpZ2dWwGm9Ct7VOpduogCKZU7uhD+b2dKyPQx22yIVrqyZ4zomDrU7k
PP/MQrn5ggw1OuUpuKfi4Z7UJxxVKzawJAS7i6qe1y9FKc92tQ01Re3WYkjeC0Z12lAUX2HUU4YmGmtqV+92HZ81LacNNY+cIP4P
GSNX+EfmU4YAAAAASUVORK5CYII=
]==],
        ["atlas_narrow.png"] = [==[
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
t6YAAAAASUVORK5CYII=
]==],
        ["atlas_wide.png"] = [==[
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
DmigfxK8oc8v+O1lziSwBRzm85Of2rYTOp5O/Wl3sxnte9413MN03+bxftIx/XfSIfeCtN/aiWms7P8il/c3e6UtTsi93QmU7tsY
bd9CoYT/BHabxE7Il4nUyRmFemL1YaShXPll0bExTv7/Gu6ZXC9GQ78tGcPfh4kNjHc7oPc/aTwBe1D6wI3+yLX5RbhpQ7c+fCb6
cNo8ypK+esUmY04MrjluxlO/a/B+OlRNyJjb5JomNO2nOEo5b/D/Q3b9LUEkKH491P85F8T08WgDHHBljH9i/23u2Cdtd+PS9o6f
fe2X705cYmvnx4pTm+ldxkcuOqnvxgWYRx4c1QMoS3Km/hPcdMMFcoPTcpxkom3OH4r3WS9HyjihP64mbKMdb1xunCmZO7Vftr1x
MS86P29ytP0SxLw26dyjH6mbfNqgjxtCZQHmW/IGPk5/NEcDubcNGLJjx94Mb2g7c7/p0rbdQP/k7DGs635CO6W9tDE8U5x9gpO/
PsXJXp9gkon4Qteub6Q9PEgZs913GifR9vTDr+PAyfOJI0Fb12KuxDvxScznB6ttvRaM1wep1BO+2/4yuZiT6OaBM/VBZkqP94KO
z0TbdoM5oW2CjKf9ukAGijkZLvXjyjM85HHl7fmZyHzYSJvfeBz/JXZOdmwYB/5w4WafBuPkTztPfnqRSxtr/0TnZdrebPZi19c2
3md8CIocn/jp1u4Te25y+f5mr+bb8KrfSXYx2j4fUqhbcLph/4XwgleFEpOxnOxwpazcv46xHYLl6DEnTLJNgPMlKXrY3v5Zgz9x
PvH89JDcPBOwSyZT5JgOfxtyYrTtMp763YSXNuAlHqYJBP/U7zXuT4kejpcPOvSlZKx6GOm2yPqy+bV/bxyoV9abbRlritHMHy8H
W6DttWva3X7KduMStkMGPxC2L09c/S7jI+PJudDtJ/Bem+GnjIv+ENCyJtwoaav86g9nb3a6v2iZU0d9kXy3eUSf6cCXvDzfuNx4
8z7niJvybr/FooCr55p6txxtk4TzBpCDKT4zPmMwlu3h7Tkm8iNx2kf0l/bk3aDPul64LnB/yxPNdYrJzV4N+vtRRjvnGB4ku5/Q
Tmn3nAtZP9n0ho6F38HJXp/gJNO0riSwQx4eiSljQE5/cJIH3Ub7BZ78F3vpR8bj/U02c7IHDeQxzzCeHxV73jamvRDPxsAtzoU2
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
+C+bs63vmuOG3+m3+abxy/qWDxkw3rthsU0K2Ipv8Mt7Jzz4+2vFDZOReO6v+jeDnCZH8nZdI4OoN4L99enGl+26D35I7htfbloF
k2ZboLq/6JiwbcpCST23ic3Y+eHmBDiUt3kE7XJciu8+sRXIJNZ26Tpwk2t7Thv6brM/9dm39RHau7lPXFk/zYMXrk6w008pmN+n
uZZy0eZUbLNxtQ+RZVvQxBarwnFbVt8hixvZzV6iZe/nyT8bejxtl7YXp0XSvsrRMjFGvjvpmPZpO4PeHJy4RNrf3AWH+ru56n6N
lG3iRjbeZ92GbJMHUkra/bY+pkw5l5KH8pJbtUfPAZB9KNhxy19+vFaGPJxx1X8UfbrNR9GHjexD6fYT6JcfjZGt45p3t4PVCbf4
njB97AdTLkw0j8B/lPQ59xPXKb6UgWJfij8UaBl63p+4kMefwOvbbn/ygTLoUzfXraP+7v6fgP7IepIHGFNdv+Fkrwbj3z5wbUi5
XuQ7yTW98wNKt93aC+Ta3k04tc/53DE+4SZX2ynb9g/FTlzEDLnTNuYv7IVPfYaPnIYt3d821N+Pjxa4Jr1PciWUy+fO/5m/tzlA
YUzawZdrGvfIR+l82+ixT6Bw3dYz16i0PfKoQ+bdl48KAI70vZw+03ebC83TuWoD5S/98yGd7D0KopBtFFCntDAJBCMw3cxsoM3J
mZtxgcHKWDnuLVh5fzPaL8YaQJkCqe9B2nGCejQf77ABaO7mEDlpbjjZvmPCMZ3E6pUb6W1iA8ZyAreuyXfSTUwfFXpDj35MstNE
BNvG6YTmEPkOW+RzJ0jebboqv8+TzdJWzT1xdXKfNnMekm9cnWCZ5/0VNxes5kku7pMvFwpBmxNXgv69Ie3nE/rg4dxTb/TMOXiy
lzbPTbg2Tl3S1zfQ1vGIMcr0ceF0IFLHlKtlhGOa/w3aZm7u97f+ovOWfMpDm5Qp7TDBvtO6Qclx4Tnlro4JOLRx292PAs2RcqVM
PZc2bPJph57fyum9421zQTs49/xnhPalPnluh6Lp4zfPbnwo3WdCfyRwX4Ju2A5Zpo/6E7Zc72Gy61/s1ciPcBOaR9Cn1zDGnmLs
tKbxHjvnBjLl4T7bdy5qLmyjbW2rXNThA3zBMzbcuBjX4trjGtE6nnLXDer4soHO9p1/JtzWtOZ1f9s8ie7XcnH/MldOck0HQmy8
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
a47mar2Mu67bNhR+IVT23qxsk755pr4NeHrTv3GB7dBC6bZTnSC2si9jpj14blvf8gTtlb37d1/07v7AzYMc+dHDn0D3gXCbJ4DS
tkp7vcqV7aZDyjTHN8jFlZzSCyvyuflB55YxQezpN+NQm1EPF/3zvjlaLoAdeIbLWHduEa+8y7EbbS+e6T/FOjjFagO+HBcZNzka
frgxVumbvuyYP8lFfzf1rrFyqFfnipuc0waioQ27b3IwTse46xJ91TPn1Qk9fzbc9NvyF++Qr3P/NreVm4L9zRsnnGTjvf6yLSX3
XZSbXAB5sp8fCLE9ctJXH514QPqq0TknD4SfQv27foL6uebjBw8eFHOonLQ/fehrP2n/k+4TnB/OITjaRsrTfRty5fqc8YNcziU/
/px0BObPfJ5kefFFt+G5547ovkIbm6O0V8YkMXWaNw3lcr0RxsqrbMnlc5+BGt0/QfFeTmRsnzE/e21vpFyurR17AJ7TeitX19HP
teQTyJV7O+Bc9Vk/nPya9hIZv9P7Damj/ZlTrjtpz0/inutkv7G+G0nk1S/RCOaEt+7mDI1hEgBu6uAnCHhmMumIW5Al4JkSxQ3K
zvUE9L3xm/QzsCaoX/dvUFqOxm2jI2iT8ndiJbn1RG84UXvyAErX3XRsGbj3QMxY6NYfCjYkF+NqH5653mSZuOQw+afdu645mquT
/Waz7p88GVudmNQ5n5vjFR0rN/jRZ0K3NQ9MYEzmv33b79R9qlfa5dTfDUrXCw9QyKRcExdtPPz1O6F+/vT2ZK+bXMDY6vqeXy+g
fXI511M25ucpV6g7XOZ0N7x5/4l86tg+ZCyeHVP7d//m8iDQ8ypxilWh/OYL65UHW01+TSBL2rljp317kgs5sK/yuK7mhrX9ecOU
pxqvH35T9tzgtF9f8j4l584E51f3TTBu53fl9CNtvtv2JYzFO+Wi30nGm2zI5V7Le/yYH4iSf5MLEA/Zz/0MNsbW+c552xzCcTsG
fOeceNmkTx87nJuuBXKZNyaoe64f6OD8Y857+EYm51zzCOSQB2SennQHvSY3n/edc+DsHNT9E2ljdMB/9KHIg36dkyZ0G+6n3A5v
1zXUJZ977mjL7ttILmTMQ7bvzOMnP2Z7Yj3lQLZef1P+Ca2j8bWh+ycoXdf6vK6PLVe/67oTbJ97Vj9eZYyK7j9xtZ06r+qHU86n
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
HAjcBP9CGFwuNAhhwungl4e6abMOeuzsu00kkAt0ctHvpNuE5hEE1EkGQRvKJFMCe2WbTMzU6+Tu9wLt3/U/xckuE6aNiwGKT7bF
cEIfTJjUbXPq2ABTXHibxwnDPfJZnDyO4UJJW2Wd/HBbCChdt6EPhsijjK1ronkAsrbtJzAehbFP7bFrxzfXySYnndFH/7sRcX7K
Scyiu/7b4iQ3IYI+2sSNyiRjo9ukDs75l0XR9lxdMCi5WTLXvh5qAUW+9sOUj7p/gvfGlrGdceei+TJH4dLmf0IurukzbGQufeVS
Hjjg4h5dtbdrlLF42uAnWK9aJ8qUZzbQh/bIdbPtbaPjRnqKCwr+u9mr5w8ydb+M/cyfjZ5DvfbLlfbuPlu9sdpcub51H8F4eYCc
Ygku9TJumidByee228vc0b+dx1q+5No40S/z02QvntN3m72muMPO9O0+yEPZcmPHF4CD0h/QKfjhtGdSDvVJW+X6TbuTXLTvOmTd
dD/Ncfc0FOu0C3x+aFDWU2w4l2mjfSYbus+h3SZbrj/cd55QHnmsn+zv+i9X6txxlmielit1Y552vgA9zye5aGMdbbEvdmlQmqO5
Wi5K84CT7fGdXDxjL/3e/uSZtts6NMVXjt/Ido2WS1A3+ZGy7VOop4/7/JQfmT9Zt9Ux5x/PHYst94TWUe7Wq+t6LNAxgf9s96Rj
kmXydCN4QgfKxtX9mgNw3xwv/U/oxeB3uJon8WKrG8cGuE92/gTauut/iikgT5j8kbbrdyc0F7K0vZXvprdctG/eDZvut/6f6Hni
cs5M6Laf4mYv0DG/2QOcZNJv9of3xGWbrtvqk++m0wmtwzTWDdqs5aD+Uz542gcndP+EcX+zO2jZG3L1+Bu6f3N1XSJ5Tm1Tt1M7
cdMx0Xnnk772f/X/rQ1jy9V2ntD9N7SObcObXJ9wfYLW51WnlneyV8vVfRo99sTZfTb0WFOu39qe6psDTO1ecOr3ia5i4qOu/dCY
bCN6Lp7kmsbf6p1nXZ99evyWxbr254SXNvKd7NVyTTE6YdK1uU5+SDTPxJXo/uATHQH3E7f8XXfiOvUxl3c90D5pr27T2NpMcp3m
yiYvaLl6jEa3m/pog8kWU5x0m4lr49v6J1rHSYYJ03jKpa2nNhP/P9534y+++OKLL7744osvvvjiiy+++OIP4JeKL7744osvvvji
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
yHlyOS5XfYxMp/UadI6gT8dC153yve2494pM5iz6otvI8UtFJV82pzlBKWkwrt0/kQHhgQhH9j9RBzfDJdc0qRIvXMqevMrn8zRJ
ErS3v5PayamterwT0vb55W9a3LbApx2FMTOQKARBTgi/JN7spVz0UQ5kUndK122QC+grebvtCfZBJ5NGvs94cMHbbJZ+TJ9PX183
DjHFZk9o0X0THXu0T3+9HmpBbyhdTOHo+OYZPZtDeFhNO1Dn4tV+POnZtk0gc/4E8saFPPTzp74UbaasyInur7lLWTq+jTfnjfOp
ORq0mxLxpOuEjC2KcU19L4YdPw3nHYAnF0V4Uv983zyONcW3UG45tP9tLgH6buO+gDGMBWVx/UkfAu7RozlE62nMGR+iNzAN2tA/
63zO+YOcp3mdoHRdQ592vWj9zBP27Y2TB4DmAbyXq3l8nzZoe0zImD2h+yVSR2zNs35suFaefDD1hdt//ZJ45TF+fHY+2t8xmiMx
+XrLCbfYgafnd+4zpng5wXnR9kl9aXPLD4zlodHYzP2N+r7sSwBtOsYbr1wettOPE25c+V6dup/z4mav7pfxoC2VS7s2B+hDzCkm
Es0zAR3yX3Ex1rRmbqBP+7Dnk3UvMiELernnoe9PdMy8I+Cc6ja7J25yvPBgE9q1fY2zbq8OXZ9gbIqxyDN8U7uuS7huU3IdNfb0
i/v/7i9yD9/7HPV0PyK2PO35SdlTB2SAm4KNJp3XAzcDKpikCEbROZshE7bxn2EAN7wdIDcH8N6DBvdtuDTqi1xsvNCT4vg6IL+g
TIEnHA+ZkM1kr4zqSZkCu0FhvE5oWyLr/sokcvEBBhJ1BKw2bY4GBR8aUKmb77tug1weAtWVMsXFJB/B7ZdHJ0EmLurUmcL1dKDh
vf3g7SQ4YZILqJcL4wTe0ab7JnIxBLSnr5uR7H9LgvSbkgr9tFWOsyUc4GKYdXAgK37t+cK4zZGYPlBQ5/yWj3v83P0T6klfD6E5
PnKiM7j9q4eUh8I149t5ZduTzYQ27/rkOiEPHLl4UA+oc/Hp+DnB2Oq60/sE46hDfkzF/ubG5EjuG9LuE7p9Q1spE320Ec/mENuf
Fu/Uk2K98SEY72R75cg6n5OreZsn0W0nUF79CHLTTf/uy/Omp/0nHt+nTif9Wo9XNA9IHZk/m/y2Pb3v8YQ5putPcuV74if7M38y
b7TtJvC+/bXpS+m6RPpSTIeY9POEtsMrtrU2/eN+zjoPbh6SbvZSvrZZ44XLGON6igPR/RP5nrHh5LrN95P9u1/ubzvW+zmRhxhB
DrXA3e9vdhX4zHVO3bme8nLCsbNOu3Xdzfbo5P6U9q5tuZ70PGgOMdms+4qXvYRxnVzTHq/7NQfXjqHOPwK/nPzAewo6pe+m9ZvS
/RP4i+L+0H053OrlIZf60/5e2TzzOD+V48VWwA/gqZt7G/dj7s/hpw65/8HRhP50yA0pgtCJgRzMjSyD8L45ksuFJzeKPHeAieaY
uDy8T05MAzaHMDHQdpoEOCPl3RyBYTEqBU7aUbjyDh43xDrjxGWAcVUu7NwTMu3XPADZdXImTf2l7fJg2ckokfZqW3lAzbptcWwu
AzV94IE+fzowTfD0PW2UwYSTdqZwnXispz8FW2tzfQYfz3kPNj7g4afrHY93WyyIXvB6vqmXiaT7J+hH/65HFn3oc27sJphQPKSg
R9qDd9jKe941R6Ljir7Uyac8jCfvBBMo/eBJ2xkb6Ml75+7JD+YA/W2cGd/pn83XE+Bo2SbfbPADCX2YJ5nQsc809yc4fwAl5xQ6
Zhx07DUcy/XB+owLeb1vjg3qmTEiXuzesdBjOx9T7g3wGIPOP+87hk+2pw2lfeA7ZaaYd072n2SYYH7svqJjJp+nGFDO5ul38qgn
V2TxPuubR64J0yYz0TwpS8rofqbhnoP7aV3r8V7RPM2FXrnu85wfhajbbCW0cerD87SRpnT/lq39PNV1/DTok+uqoLSNEttay1jq
o67pM+u8dv8GbRiv6xM32/POHIF8vX9rnLjkS//BST99mVwveSfnC7L1HLVtP98gl7JO8+WGHDNtc9pPNdLfabeO+5eY8L1XdMz9
EkDOm51y3Jah5Uo0z40r82mjeRKnHCps031bNn3oD+io6/kuur/A3xT3Ssz/bZ8mtvf5w16AvdGFPbNzkzH8ibkf6ZoH5F7Ga8uW
e0Twl3mQZAqUyRdhqJPQjT2DUL8ZzS8JvXn3UNrBAHJBSdi+N4CbE0+BoZFt46FPTBOgOVIu9VQmHAengaIcvNtkAoxJ+7S9QCYd
jc6nQwdgnLSZ+lCclL7HFsi7JUf6oiOF596YbJO8eeRSDp6NIe/RHz716817wkNVj5XP9lW+jSv9zTNymChMyk5S728JFrhp6nrs
ucV6IhcfP4RlDMHtgevGN9lKYEvnVi8mGzykeAhOuZKvN4oTjAn9ZIL0feq5xanj5n0mQZ6nJLolaeNB2foeWdDZ5LzZdgO2Qydt
ddKrwZj6M6++5xm9Mn4mdM7MfKp/k/OUvxwLu9BXLhfdttEn9qJ0nej1ZUJ/qJnGznjud4nM6SlXxgiA62Z716BEj3Wze+JkJ3Hj
65jJZ/V61ZNxfCdP6mqOPdlgQuZU2k/+PCF1UkY/rjXyY9uUP0DvIU64xZeY8le/v+WMSSfm4xR3oPsneN/7Ini67mVttG/2o2Cb
ttfNZvmx/oabvTbZGr7vviJ91fNpwonL9+rggZp76lkLUq/bGmk/n1M+runPF18mb65LyICdOm5PwM+nud3vN3Tcu59Anz4znGzF
eMZeyqEPfIbnZqccU8DjHNo+yjTPxpV8XX/iEr1+TaCceHhHO67aw3XffthTm3PFN80DsIk8ads+fySaQyCDNsicmnImTjEhHI9r
539K5pC/7KeTRGEoXGlIx3RG3+emLOFEa0MQWJT+iYUGbp6Ni/stMVJeuGjj5nAKVGQ9/eRQR8JFIFHUzwO3MlK43xYP5aJYZ3Dl
YY+inieu1kUk/wtark5mm+2aZ+KiHfaVw4SKbtp+09H+tM2A1z7azvFou02k9CPPuaCZoJEn76eJOqHb8vxyoAX0o63Qzr5X75dD
R+o3AbmwNVzbIbSB3ZBpygHyvSy6ykW7/Brpe+rgm8ZJbBu2G5oHGMe81+/EowdtYwl7MW4e6F6g7eA/xfgESi5k2ie5uRI/yrz5
gL74Wy5loX3mPt93f+FYFngYl6JsGaeb3RutW4PSdQ3nM/fqKnfqtNko4caI+xybYsyA3pQ1ej52W+LLeD7ZPfFiixtfb3DyuXW8
6cl73zWvdejY9Sdgl4xLxqD0nAZbvk9ZUkbuu88kd4N+xsUJvRZsaD02tKyvoGSsMw+2ja+Y9hTb2n9bP5C9Dz7GVvP1gXLCaROe
6H4TyFG9N20g+ysf8vdHiQndL5HrHuMTQ1zpp418f+Ka9vPIBnhnfKrna7ziH9d55aIeO51yd4J23Ta5xOueQtAOXnyKLuh5iyeR
Y+c9HDlf9En3P8G9m3K5X+p2L6CfH56Ukzqeu+2GnncTev/ZYGzPB2kP45R79/jOoc2PuYdprs4dgNIcN7Scn0A7q0PbKWX8S7w1
EVD4Ply58W9lu/8kGCAoEIZrJgmEOx1sJ67N8Cr8Ile2IRCQIR39MrHhSKNzxUZuJJRRJ9wWowyctP+0uJ24kGlCJtvELQl1QKOn
utHfn6h1vwlymWwyWbjJfDnAtO3h00bo4wa/ZZ8gF/fqw9VDUX70+OTLL3Ax8fDT7zf0IZuxM2aBX0e7byP1ExmPXCmf6AXwF6Xj
5xM+/QSXtm1ZX2xuHDWmuZNoHoH9GTfjqfMBtqd0/Q3mQsonCy0xbq40Hhjb8XnOjZV5Z5MvY56+2Jgr4+QcnGIv4cIInNfYzByY
Y/X9Ca4XXf8JTx/Q7ONG8RZXiRyPvuYrClfBOzfazQFSDpB28tnxtPstJ1K6rvHixzwgOO+M125vzHR9vzM2fAef88mPM91/gpvn
HGOb21vMpywtP/yZy1ruCXC8HKpechjY9EnkuvAp3NzTH7lebU+7nIvE4y0mJzg/0jbGLmPIif9e94XbXlC8zA3XrK5vaLeun2CO
aHkSN658T3tiKPtxdb95+nDS+/mEB8BPY9910X6tz3SQbuS+iKsx4RqWccI47jmap4Es7um1m2O8rLmZP1In5Mp3yf0CYnWS6/UD
R8K1Xi7l9J73Wx5M3GLQNvB2vcg9SOrR/YiXPGud0DHYXOIUDxlTiVyjJzRPwvfZDrk8N3A/5sZfKhbhc8PphO82E1KgNJYT3M3w
i/Gbq5O2oNzkS1mEBzbevS5CGeTAjQT3aadpvAna3o2cmJIP6IOOYKwJ2qZxs79yyW2STf2xH/evXNjYA4S6kHScCJtuKUfaHnvT
14VHP6TsG5LLjeVpgTodAhouEB7e+v2GtmPHELbyUPiJrfQf/RnDjQ14nYuAMemTucF36nxbbAHFeO6Fw3GQ62XzJXL+wpdjJG4L
r3FEmTYz6Ne630DOMxbohxyvCxDtlDnjARupI/w892LVgKe5iGvGQK+M8Y69BuP48cFCnYVxMhbSvxtuGxDkucUENs1x6ZOcvn+x
P+/NDS6s+ZGH+PBq7t9s1jFujDIGfZ3PafebzShd13j1o7LrA2JqWhPbnv3ODQ1X22nHnE/w3+aieSBzVNvxBcihXK4XvnM+Gvu3
OWQf5NBG2k070p/44v5l3aAgwwmUkx83ICsyOkZyjBvEgLnBHPRp3hOM2wfkjF1tR7vbuibfthdMe3W/hrHf9Y3XmMu94Aknrp5f
PqcM+IBxbrlQ4Dtkw7bOQTjaRrfYd36njybb6M8tVrI+91yeDTJObLtxAeO09wCpC9yv8QXUybyf75p7g7aZ/Omz+37qu39zYZvW
sWV7PV+ZD06g3OQCrVPr4zmh+03oGGwu0bGbyJhybOyMbczR2tJ20xgJ5feKfc0dygh+WTObCKTwbgAQyOCEiIn2C9kABaJttvdw
q6K3gEgugCwmfa7IhMLwYcgbXzsOPpM84H7aYDcyyN0Q2E+7GazeN0dC2+dGDkzJB0x6qsMESteJ5pnk6s1p6g+wwSuXiQBd8aH6
5UH85IMc2/7cw0lfJ5TjnSAX8ncSc8I7qU4yCXTS/1zpC+A2Rl82Xwnk0+fcKycyMw9OGyb60Yax0cGxnYdudm1301F7GQceqNTR
d7fFlnHapulXE6Tz/cSVyBiEb5o74OQD3plTkCM3F/qA98beTS7z1ZTv5ODdSabsZzxY35y9WDXSRs3Vm7d8P8Gx0j7ooVzEZvr4
liOMm65PYLOTfrbJcbc+zsu2YXM5x7CFNjLOfeembPKzyPlDO+eAect2afdbHqPQ/gTKyY/InvHnM3E7xSVckz19h15eaQdH5puE
bbseON+45lqhHbv9CcjhWNi65U+f8e6UV7Od8vmcvJ9s8LdclbBN921gb+LKtYiiL3jWp8jVc36Cc5niIY9nZNlivWFMg5TL99TL
/6IjfMqwIfknIPsW4w34XmKuY2DDiYv+vTZSlzK4z3lZt11DfTbvTLJOdcJ9Q8fzZhv3BF1/wsZ1guN03Gi3rDNPv8S9ckw5auJu
MMY0/6e+N7nw9zQ3Nnu97Ml7vmx4meOtk/5wb41+r3u5jkG4iDuuiZf5DY/nRepSTm2X70/QnvoTvbzP+HOu/qNvkjBQCq+AXNsw
bjK2TRF95PIg6hjc08/kZt0WYC2XAZQcymTbjcsNvFxutHoiMQZ1ytX6Aw/BvKdvL4LYYFoImiflwt79DhgQXT+hxwNZ+t2LXPqv
7fCJXPrGg4v+g9vA1DfUMxbvpkUk/eaCo2we2B2TAi/ohGcb/ZgJwQ1F2sZN8eQnxvcdVzjaXrbjHW1O8dVAfuXqpODYW9yDlsdF
oDcZzu2NC19NydJFuDeoLhDNA9q+xhr85pAcR/2bx74ifQ5fPjemmGB8SuY+2rkpax+c5DKPdr6aYCyCtm8D2bd5C3qxaiR/cpmz
su3LWOjYtgUeKJuvOQQxscntwQXoi26TcJzM+1sfbN9yJpynxgac2AQ5phzl+tD1wH657iCXH9GEa5BzonkSlM7pjV6jXoBdWi5z
Bzr0fBfYSltzxafardsmb9dZn/MUHfQnpWNONA/IeZEy9njyT/lB0B8byJfreNsl80fzJE76CMrJj9paLtfXbIOsFGICuTY9zcO2
zY+CcHjIsdBms73tjH1sxLgU94nmSX18y4W2aRu1vbpfc5zi0j0nmHzbyD1vQ72Ue4t5oB07rswf9FUWbIbt7NOAY8ohrmfaOPdp
vc8QtJ18om5db5+uO+HEtWEbA65tTdn6JJCDdpM8J26xjXHqu+WJrf5kr2184/BTbLlCOVKn3H8Rqx1n3T/Rexg5XM/EaX5jL0rv
WVtOkGfL5kmk3LRNe/Auc+1f1s4kMckp1ObYxOZIueSw3db+9I765JK/23Wfrpu4bjxgC660l+j3XbdBubb21G9yvIC+bcMX/Em5
Or6m6yTjNLZc0/t+Bk7M6d3ExXVqexpDrq674dV+tGPc0xibXBNubbdxTv22d6/1xin3n46vjz/FxHcbe+oz1Z24TnjpYzx0fXK8
8Lxw3d47hyZMfU8x3223cU7tmosrfV7tMUEuZE/5T3Js75Sn6yeob9c3XtpMvnhB93GenvzYgKN5Gtv7U33HW6Lbg5d58cl6mW1S
nm7n+65rtA4bTlzIdHrf4530dM51/YaeH/2u64D8kxxTXUJf3dD9Ei+2euUSG2fHbL/vtt7n2kj9Npc3e01tp3fKt/nqBOXq+p/g
T3NtdnmBckw2/B3u3+nb+Im9eo68YrKDaJ1OMp14QOfqLeadFxsmG7ec/a7rEqlTt91k/C/8UvHFF1988cUXX3zxxRdffPHFF1/8
Pn6p+OKLL7744osvvvjiiy+++OKLL34fv1R88cUXX3zxxRdffPHFF1988cUXv49fKr744osvvvjiiy+++OKLL7744ovfxy8VA/K3
Uv470b8plf+cnnX9/MUXX3zxxRdffPG/EviN1PmLffoXbuU+iefbb92W4z91f8VvGz79cqZP4G9O9xmd11+C9MUXX/zLwDn0PzEH
kS+23+j/F2SH/tXvgD8N4K903/AL6d+BcVIIDGUiS6PR5kVYx1LW/nM/+XxzSsrS+kzo/glk72T/0w8BPdZmm5R/Q3JlQOR9/1r8
DTleL9Cp28vC3TqK3gi8wPb+iQFB/VTX/U9A3xd9XrH58t+BlqWfb8CWPUduaI4G+cI/XcL9lJNeZZzmR8fDCxcx2X9O4lOc5v+n
dt/wJ3iIdf8kV2/Yf4rMNWz44X6xZW96xWbHDbeccvJNA67Ml72+geba8gd9t3fgE7k6T/WcmdByC/x++vNI07zakL4HLUPr1+0T
m607lppzAjz5A4TXXNY8oGMCdL9E65CYdMxxJn030I7xsKk5jHpzoPukbNccDebvZodPkTkVmV7G3+A60fU/AT5gz5t1yNc+fsWW
74x1/7Rgv892HUPUd13iZsucI665jpXxd9M515zMV9t8Os3NbnvDTUc5uw58ksNS5qnfNkYjYxx/55/T27DlggnO6w2fcHXfxidc
IGPjE/S4grL9GcDmENM8OqH9fIN7m67/Bd6QFPpXv/s3EbMOY1NvojglC4ChdRCK2F7jyDclpYZ9lJVNhn9XtJ9vBktZpv5c8++9
df8EhnZMHeaCpn4+q8MGClcnI8kfcJ9Bm/JvkAvk33vliswk25s8osczYfiuxzgh5RL4FDuh6wuHcGz0cXz8Rv1U1/1PQL9PZLkB
eZ4m5d9xS6ITXpNhy9LPNzBWzo8XNIfAzhb95hzP+Y0vTzKmHSiZlN00KfONS9BOuW7YFhXG433Xg0/tflqkT3I2zwZkxUbo7cfW
3/nXTfCpn4eT3tBOoF//vVv6v/RNeNjY1piTbybARXu54E37JJcx1xyA/nzc8CDE2pG6plzabZLf967VPFN67iUYZ5MLXeDK3N4x
Nm12mucmV+ZjrxkrDbnyY0Drwbutf8J1zz0C953L/PCUdc0DpvjKnPVqd7no6+a8bZx7gZvt5aO9uY7x4U2Z9A/329phzul9zAlb
LhSMlTH2OzkGuaaYnLDpKPD7ZONJ7xsXtu5+xpyxio+o3/TXR/qLYr0+y/cvezDG8572jo3ezn3kPMUqyLWLMeXl2vMJnPbkrWeD
ks9bLkxoqwby3WyUbU/9HAN9TzKhu3tbc4V2cr1NPU/7k45DQFs52l6fcBFP9k259M0thwHaZZ7mOe34CuXfwBgUZLauOZIr7SPS
TuI0h6a8DLDPlDe06T84mhAwAUk825duBzgFWAvDlZL3+U40DzDh28dk3QtAPp8mt/JpVA822Z+ibLfFw4UZe+g0A9SfZGQy6f4J
ClcXRpxvAKROKf8GufQn9+jqRjDlzs3ehBwv7Z1+ebWXconcaJiItthr0JYruhjwyjHVdX+g/xPUbxPoRccJuUC9AL9lIkhkPCW2
hRvoe+5bln6+ARsYn2kXnvFd2+uWK6bNC/zGLbjJ2PbJRd85wP0Ll3E4JekNW87hHVxd/yJHozfMr2ieV5zi6QWM3fqdYqHb4TNj
A3+aaxqb7QUc+LLrT77Z4NrDfeZWIJfxc9PV/M49+snlhty59JIPtVXmV7mxjzlr8kki83HHUc+rl/hChpYr7W79i1zmCv1uPLgR
Ms+L5mgur60DPDffJdyccu+4vTmD86Qf0PY5z+3Hfe4HXmwPH1z08cCtPH5Qdn+y6assxmf7fsI2H9N3vX9ovKyxrjc9/oZTPnMD
3/adbH7jmuZQ2jjz/mZ3QD/jCThXBBy5d8s1bgN86Jo5xg9tjgePe9fun2OrQ8rJ9SbDhNPH1Nb7BOPGPr2/o2SeOMVZ2n7SyzHw
ITFy8yXFXC4f0I7ynfYFGU/ZP9vL88KV5xN8TkE26twDZ93GJdpOHcOfwn2AsaqNsffJd4m0cSLtJGjXfk6etLvIjxMJ6v4ybhOa
dAxIrlnyAJMbjUYOSsD7dScBTy/qzQNM+BSuBAV1fZDN5y3w8/BOW55NWtmfq3VbsMjll0HuXdAoXNOGGw+wre2SW5v3RgPe5pm4
0M/JY1BYhw8p24au7eXGqX2ZPtj0bLn0K3JZB7QXY7/4UR3VTRmmuuYB08EWPZ14DXmbJ0H/PkSeEt+n2HQ5IcdvWfr5BsbHFtoO
nxlD+My604LdXF3v/PP5JuM0P3x2nGnD06ANhbGNsxu2DSZAN2VonOTY0Bv5EzoGJ/SGRHQ723Yd2Oxk3un60xgNfQYPPun56Bzv
fg15Wj5ziNh0TKCvG278p//VifdbTm1kjsvNBAXuLQc2bKctkM9NbMYg7U6HheRqv/a8erUXSDvLYT1Xc2v3a3gQyA0Otp4Og903
kfFAW3WdYuI0vxvqBSdcyoLML/oplx9zcq2hf86nbcPJWJnr3PjlQT73UNjv5sfNP8jwap9ea12X22/m3u6fQBbXWWXnqiwp101G
5wp26nyVe7BEcwjzKTrQj3HxBb6c9nUnP2KLHMu5AvRdtu/nhGup4yOP+Vlu3hn/lNMcyrUr5dSf3f4EbHQ6T6TeN9jWa8ec+xKf
T3GRtp/0SrlueZrYMh/Ix3OukRT9M821RMrWeUGeF66OsZ6LjdPawfscO+Mp68QW9xPgRg8KOlFe11j7dj2l62jXfk6etFXWT/w5
R/4L3cDNpsalbjo8nA5DE/qkT5A70V9Ae0pugtuR/dwc8qAXY8PFswZOY3LtuoZcvM8JnItsgtIcgvfYmMJ9LowiE4dJo3nk8sMJ
9/iJqwHu5sQvnPhm41IOx/ML2LZJdwFtnkmuXJAmXZGNcac4s4+yZMKhD9eprnkmuDj63EmBd6ckDX6ZaEvdT/GqSyLHT9ugXz6L
nvMJ3htTgEJ/uJyfFO1+kjf9ozz4oH1/s18vrAl4UoYbl+NuczlxO/Bpp64HNzkmwPcq1wv3ZDdKzzu4bnmiQfs8GDWaB/jTlx57
25Cd5uPE1fK1LbcNhetF16ed9HPbrpEHgwbvsJl5epPnxIUe6KXuPG8xeOJqv7oOvNgLn6UdKGl35aFwpX6L17Z9t+1ccQL9kitz
WesGTvMbrtZfveS0vmVuuL7KSz7t2HUtF+13Qb020YfcmwfNs76jT+vRcL/Q64L2y3avvkCG5rO+dW84RuZQrsqScrWMDecb/Ttf
8dx1J660o+sY4zu36Mu8zljb/Mg7ij5zrsAJhzbwPfXNIdBB/xu36Kz9zYO8R57e9zSMUcc11vM5sekI3MN1vVDvG9JeXlsP6k7+
67aCon2yLp97LKG/sbcf0LAHOtOnYwvc5iPjed9xq6zgtg9QJ+63fX2jOYCxjo6px7TGilNMAG3EmMYafOY13212F4zV+1vQ/nMc
2jeHPJP+1E82ztz0X8iXmxAI0MJmmx4EtOMwePaZOE9G4x3FRPzi0OYQHhoNfAxC/5SRYt2mI8DxFDeDjCtHg9L9Ex64TczdX11p
63NzNJcy0t7J7oHIMajHF80h1FF7UXqCA2zlBGgOwVjqCC8c6ucGoHVujuaiXctjAs8YOcmVUA6fsx+x88Lzy0T7+3PHPJg2HAne
d5sXGRopU9rLxNX+PCV8fSPQS9/Dh7zOce5PfqRPbz6IpdZZTsdons45CX/6ZVvGk6t5EhTv0c9kn22Ms+4reGectt8/jQnqO5du
0P6nvLqBkjKgt/N/A7q0X9C95wH267qEc8wNJc/onHbnnXqeNpn23WyAfHB0/QTjPO1iLhXtl82PxkS+R1b0Sju7iTnZS7m0vb7P
A4tr3otcck3ziTJtppsHGKv6jZLj2M/6KVYE8qSO3dY1LtGxuHHRVnkm3Wi7zW/XTrhcu7Rzz1OeT/PR/AYP/pJvw+bD5DPnm6PM
rerrnEWPTS5h/iM+c22AR/sYr913gvuKyeZpt863wvg0z3kvX3J7v+noGNoq3011J2QsIuOUY4ypmw9po7/MGdT32owPeb/ZCnjg
S5vqU+6VUX8qe/MI+uaeIeeTtvYdz9t8lGuKA5HxIJoDoItrPUW5Mk8bCz6f5NKu7Yf0h3ZKGzTSL/jeezg3vbdYVRdtwnPHKMX7
ftdcmaf6bLWheYD9u572m79uwG7073hv3N7D0ftbQOk62zWHPJMu1E82/sX23WkSAgFa2Ay+HgRggGx/4hJbsIKcHCiQEygDRnT/
BP0pTEx4Nllf5GKyUeBx4k0TE1C6fwIOCvbpjwjajOKGlOfmEOhGcdGluJkD2skvb4y1JWt1pB9cjMvVRU5QmHAne8GhLG4oGN8D
cdrPa3MIdaSfsmVMpHyfHLjTDu035e4+jV8m2t+fp9i/JYuJ61WXjac5+/mGjD9sS0lfcU8b4sGPURuSS2yxqM2m98ifB3dBmdr7
vusT6Xv8xBgdl86J7it4N+UE+T6Jia19w83VKe63DT3vKN6bM7p/w8NHbiKRJTcOjkl992+gq7HT/suNUPebYE7tevpv9pngAV7/
qMsEc1JzCA8nrmmUSUawyS/gcCPXsYP9eZ826zbNRWl9TmiO5DJ2jCngJtN6rvCc7AUX/Wyb+d06gJ14d9NRe9HfNXXKH8635mgu
2kzzPHGaj3KljhsfPCdbJdANEG/AgypjWW+b7pvwAEW7zAc5n/vD5gnO79YtoS0mIAdtzE/e60P69v1t7Uam3tfkgT7RfRPKr60z
fyGHOfG2n4Ajx3KuyDuhOZIL/WwjN7bJH14A7Oi1ecS2Z6Af+mXeP8kFMjc1kI/S9c0Bcm2mYHf93v1Fry0b0CHHpR/l9tEkQX8K
99jWOTXpt9lMXdTV9SN94Rig3zUX9pELnfJsNWHTd7PjSZcTTjG+YZtLyDDZIO0kaJd+bh5Kj4v9phxB3V/GbUKF6E4TWfdLoHi3
P3GBzVgeGh0Tx3JvMs2AMRCbI8F725Pwbo7dvjQBdHHSmPSVszE5V7B4eOBGv+YxCGjjor0FBf2Ri9IbNRdXCleT0Wmx1Q6O7+Ks
vRPbpHNsD8ku2vKqb+p90tF2AF6TilzopT+AX3ab5wYXIuTlfpq0E6YkN9W9YOpH6Ti96Zc8zdnPN+gbYgefpq9cEKzDF1uSlov5
qA5+vGrdxJYn3DxmWz+CbYtIcyi/7zc7p7zMNZ+bC2RMNz61u3Nv0seNifnV+bjZyzwjtDnvKMwfSuaPG5ANORwTXopzlHenXNNQ
/ta10f0mdGykzbq++zaP97S1Pz4hR/j+xbe27byJzj1nuk1jsxUl4/UTHSe+RvdtyEXJ/GxfClfqX+1FO/O7/QHyUtp2E+RSDq6T
nTxMd//mcp6fclfqfcMpb7zYynYtzxTzpz2OoJ1zl5zffmWcFx6gn065wH1f1zd6XdNXyDvdn5BxJfJAn+i+CWxjjs45bg7MOtps
ObpjgMJ1khP4fgJjAQ/RjGm+Au6jzT3WN49AhtzLq4Nxwjvb3vbkG5ADuU56JTKeKMiw5QL8s9nd9zlHKOl37tHr9gMFgS3dK7Tt
KN4rb/p9Qr4/8f1y6Ct0jHHv2apB7Jy4OteAKd+Ik/0ZRzk63vVFY4tXObqe0nWZQxrUo0+P2+cN8Yu9mlDS7tRkJ0MBF6DGxCU2
YxHQTKQOChfHduhkRGESpx1jUrcdHsWmK1waVC6uKUviJBccLkITj4s+sM4xG3ABuZBxkoVr2m7Ss+2VC8mGiUe54FMuoAz6MvWm
bDryPmNCnZ3w8GUC0m7NI1fDpIftTFhbfE5QnlvdC6Z+06TfbDXxNGc/36CNuGIXfM4Vn8hjHfcu8hPgyARPPxfs/idOuYhvyPYu
wPZ94TJ35YetE/CF8jeXY2+x96ndReesnFM/hXmZe4o+OG2KJ+Q80c6UTw7uzUfO8cNmghjc/Dih+7sh6/rul0Ce3BRlvPhBkecX
38qT8wb0P/G9ySRXr7twusl71REOfUW7bb0Gn8RdtqWvc8J65e1+Ce1FO+9zM5+8J6QPHZ+8o145p8FL7jcPItu0YYXz9i/AgP8s
U/v22gTctHffBDGFHJ0rJrzYLP3nv56Bm0KMpB9OwE69Z5tAod3tEJ/zjCv6cA/HdH/CNGenuhOcc8YX8F//TDzEw2b/9o0+2GTy
/Qn6yfU7Y6p9crJ9xnmuHcrrT+/BiWcD/dw3vOglXBMoxOe2X6W472yOHF/dzKG+h9ePFLf8YMzrT67EhHUU7ahfN7lEvu85Lp84
reEdY8ZC2wtsMbzJAbRR14OT3ZzL5piUidKynfIqPHkeOPG4T2wOeWgz1U92+WWe5sseOAWYhAXbROp2L1ygeYBOyffcO9nboafE
7+Sgv0ZtGSY0T3Jlks8Nz/TVozmEX8koXAmy/OdWyKAdWv6GbeUyceQmAB94mFHGKfj9kt32Sq60fSbehnZULmWzrwc0nzeZQMeE
gQ2QWRCfmeiaB+R4Avs70ZHr04PHLxNtqXvB1G/T5YTkac5+Bqcvt4w/JTj8MuWEzY9ysUj6Lwh45tqHDmKuZWz0JiL7ZwzT7vQR
wDY5ngtsx8FmC3GKvcnuwAPPBMbSVoKizm42Wv8T+l+AOEexwcuGooHO5hfk818Sdbsb7GMOajunT09wTmddxtfLQUigTx64+705
zDju94nsD6dzjn7YHZnd9HXfhO2yDn2cD1xf7Y8t5EKP03ptnJxgLGfbnBPWGyvdP+H7jAX144rNKMrX/QXtkQtf5X7Bwy59kefV
ZsA4VA5sSP9cq26xmvmTe/c2cvVa2/0T5irnzg3dP4Gtpzb4A3kpLzlCe2uLG9BhGhd4kMo9JVf5KdN98yTQp+N927NusTHZgbqp
/tQHYIOMZwr1k5z5fgPjUIidPhz1PhqccqL7U+Xx3vnEcx5Yu/8J2DbXrpteQptoN+pyj5lATvexzSM612db94Qv+5KMF3mUUb8Z
a3DBy3PzNCfXKQ5f7QWQAy5iAy7tlb5L9Dp6g/xdfwN28ENVnje0W8u1zSG5Jl0mnlO8Uj/pQv0UA9T9pb47TdgMD7YJ2e1euEDz
JFTUBG8C7UXW+0m2afFrGTrpbHLJZbJx0Rdbom6e5KL4nPfwZPuUf4P9bZ99kNkPApOdxGQvbd72VudP5AJuzLPutpkQ2tPABsim
7Y0N+DfbbzAhy/9J/18m2lL3gqnfJ7JMPM3Zz6D9tL3rzTwl4/0kK36m4CsWcGTIWPCgRoy6kJ9Af/NLb9ZYKODgyninBC2XG3D7
w+miaP1JP3CKvcnuN07yn7YCyERhnE8XQ+AHpbRH+tec3f02IBN2duHm2Y32pOsG+udHH+XkCh8ynT5MJFp+7JTc8t1iQj181k7G
G5wU2tz0pU9/EMl8K0fnxgmMnbGaHxPgcn06ySOwg1z0Oa3XGScT9D/3FPOB64f13XYCsiBXrofcw+PhoQ8NzSHwE33STrQ3TrTZ
5KMJmbfoixzmH/WmnGQC5jrGdO3KOe366sfk7p9Ql5sPwWkPANQn6zJvoP9NHoBOtqOPPlAGxnAu0kZdm8fxW48XNE+iD6En3HKt
9qJdxnXmotuHPmzR48rZ9fl+A+O57+u5Rt/TutPIPGj8o0vq53zvvhvQl/joWDJH3LCtYa7d2dY53hwJ5LBNtk9bmY9ua4eQJ31r
bsB2+rbXrIZ5FL367EHJ5+lQLhjL/TLtGD/X/LTdS4w1Po0rYc4yx5/0u/GnHxMZIyJzeWPThfqeT3L9pb4bCJOoV+8R/JQgNjho
CpAL+wtU1M03QWAAJFxwTxMArjaqcjmOyb/7NnRQJ0ECGP2Qh0C2vvsnMgBYaNB12ihN8jfkMiEgH/2QiXuKE/ETe3Gfts8NjpOk
+09yAWXLOECmbZFt6CvjygUcmeBNOaeJsiETzqluwy8Tbal7wdTvE10mHq7ownx28e0x3NQ2jKOJF2Q83GLeuby1MT5eFzT0yZhG
TvoZX8RDxv0JxKAHg0bWU7xvjpTDZ+yHnNqt7Q5yjtzgXGYc9Exexu3NS8IDSuf0Hp8Yod3JB+YCxrMddakf75Bp87dwke1NLXJS
7+ag+03woJbc6NO6wD35IpELtwcOClc43bDwfvOt8NDX9XC4zt5snlxcXaMzT6W93ZhN44rcSMOFbh3/GfvdP5GxYF5GFuQz5pSt
Y6WhTrTJDWDOrX6egO7q6HqVh0fq02b5k7wJblC5pz/F+eI9ur/EvTz6p+0LD+UW+7lJVpb2XePE2flXe2XeMP67b0IO8zr37m+y
zg+t5rPmSb7OL96jv3Y0N3b/xnZIbq7Olw3a5wEv11LjwXFe9jratXNU9qXNTS7GVg99oZ2dO+bHU45ouZGJ/uisbsbISw7T3tte
oOfBC7pP7ytf5mPmwmzfct5yfQKe9JM5g3p4teWJT1vJg/3oIyj5vPlSP8oFL3Lgt9TPHHHaS2wwrrr+hpwzqcukX8o6YdvLdowA
7d/1YNOF+slfv8RFNzCBIaANsxNBa/K+Te5s7yRMLoRkYr9unlLR02SZDNLo/sjhYmd/ZO5FZUI7yCA2ONHNDdkt8WQAaCvsBz5N
FnLBkfZ14wOHOt8mUo5nYnASUrzviTohdUQnkjRycO+iy73P3T+hr7SVsas8cBhfL3HhYrONzTt4pneJXybaUveCqd+LLg049DkF
H7qR4JpjEPPbRgBb5mai5ftUti2WkUF7vx7U8HVujHjW/yZLDxG3DRjjm8xPSP7mUA7GZbzOd207QGxtNjSOs8BHoV4+5UGHLX+d
4pzSdX6s6Hq5Jv/w3Pppjy2+AO96TaBfxgPxS5tJfsG7HMf5zdVNCvJRZ55tHUTPCfpo424LJt+K3rBa14dl9KO0LRJpY+TvXN5+
kbN5QB5wsJH22LDxgPY9+ioH9W3nbt/v9DUyWd8HMtptc0c4PzI2et1Km02+StDWGJSbudJx0X5oeOjIOgr16OlHGP134soD4kse
O8Uq741J9KQdurR+gHYdfxPQwfHS7/Ait/aE6xT7zkGf8aP32CBl2WROrlwTMraRIbloux1ipvzdXDnH0f20Fp105J32cdwtH7qe
+gynBzyflRvdTr40zvM5++feGWxyOQfN5f1epP1eMfVJGV7mY85723dcyau+zdNQLvgojJHzFa6cEw36be96jBvS/0D7MIYfjXiP
Xp0jX5Fx8Qr6nHLuq343ronHWO56uSjok8COee4Q1P3FV0mGcW2QgTklYwbOjWPDCffC5eS+OSXfT5PFTflkxEb27wDOcQy07p/Q
QQZWfmBIaN+uT1AcU8eiF3y52FGmBNZcbvKtI/Do7+TmHWNlmwltL3RR50QvDhMojp3x44Jh0uJdbq4m6CvjKg9b+tSN9Dbpmq+T
aePkR2OQ9z0BpzrRPODUz9iY0DwAW1M8yPRmAZsnJ+NNMSwXvtp03WRrHsG7jBnkMyaznnsX5yn2O578sOSCD9T7NedsYBz6wn/j
QG5t33NDXdNOPG95FbnhaP2bI0FpHtAc+lMZuv3UZ6vXtvDkx5lTH9EbmsxRaT/z4WluI0OO48JojLqhz43S5k/GkKs3r8Icpu7t
b5G6EKe0n+IDUHfyifPR8fs9fZt3atdcbe9sk/HV7zeujml9lnlkixVtzVVfGduujTyfYiHHNXbUTzn1BaVz5AQPwdybU7qN9qKc
NuRwtV8s9M+9lDlt0/W2hrkPeIlV3jNu7g+7TcI9StcnMocb39xrc+Xacj1w7mYdfdIfOWeMkeZ54fI5uTbbU99+7r65r+F5ihsw
zZvs65qYzxuXfvSZ+3xOP2Sb5gG9L8PnHs6cz9nXeG0eMM0zZTEGerwXULoOyPsyH3NO0Acdt5ik7Zaj7U9f5+Y0dub6bf/VY+f+
JnXrumm85hIWYkk5nD9b3Pd4Ap0neUTzyIUt3Gc1Nr5Jx60eULiqm9xbe2RCH64vwH5/yZdJNgW+9du7zWE9mV+4tnqRRuC++d2M
3ni6f/O0sft9g/HU9zb2jQv5adMyiE90lCvr+hlMtmxkm1N7bdH1CeSybb+79W1op46r9AVtHPOG1/G3do71KZoHdJtXNA+YbN1I
2U/tMw567BOaJ8dNe57GPr3f6k/vNj/eQL+bXt2+60TbcZP1hJSncRo7YW75pM8Gddry2Ak99os9tjbN1bE2YXvf9f0s1H2Tqfty
v3ElNr5b3xedJ66tT8br1qb7T+2s+yRWkof22UeZuk9jkiXf3XzX7af7xEs8bP1vNpn6nOpF55zTOHLd5E/c2rbdun37dsKkY8d6
8/bzjevUpp9P9T1uP099tvpb336+1ef71nlDcyETdZMvtz4n0Dbj85O+YssFr/mmxzS2uv7UJ/E65ku7qc8NJ9kamw9P73q8VzQP
UFbG6vYnTDpOdSlz3oNNP7k+8Q1cf+HrBl988cUXX3zxxRdffPHFF1988cUfwC8VX3zxxRdffPHFF1988cUXX3zxxe/jl4ovvvji
iy+++OKLL7744osvvvji9/FLxRdffPHFF1988cUXX3zxxRdffPH7+KXi7+A/evunKLb/2P7Fr8Bm228XfMX0G0bxx+23g/6vivxN
sV988cXv4U/ksC/+ewP/T+s+vzTm37kOsQ5Ov8kcuaZ184tfwVrZv/n634HJj7+D/o3H/5P2BVvcg/4rCzec5vD0m/L/VZh0pO47
r2dM9koQE+Rx/4JPv/9nYforOABZpvoT0GHS8d8dEykX98qTsrJ+/jIvm4Skxa+k51e/55/N8Ff9N34hDGy/0n3CiwF7oejnUyJJ
THKZnNOIP9l0YrtPgyrBmNOfdUDmKfAm6McJ+ScJPll0m2dD93vFi/83MG5uDlsm8Ym+CX9Ton+u6CXGGozt+NopJ+pPkX8q5oRp
/iLPVC8+lW1aAF4Ob6d4bZzyTXNm/hKfbsKwrXMy5/VPN/j6/KZz92sgi/7rd76f5H4BNtv+9MenQMb2wU/wU3uLkxwv9ha5Rkz4
hAvAtcXjp3kG+0y+fl0Xs/22jpkDu/4E2k856mbLCb/8mZW/gzGmdfMExp5i4iexhkyTvX7C1Wvzlis+5QXISd/JHy+YxsSGtxzf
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
9YIj65oHMC/QSRtZj0/NHxRt6bvmAYwHD+/pZ7wqY+J27rA/9/b32XMEJf12kku/Obebq+fOxoUfGTO5jHee9QNXCrE6zQf7+RGU
PsioPTxvaHdz0caljiBt7xrZMYtcWy7Uj9wbE8SiOSPXf4pxPSH9mPHFfe9XTvMaqGPGlx9UlWfCPziaMDf4J9zaKVTXn/An+Ggz
Ja7kSQO/4MTn5O76xotcqf/U3knW9Y2W/xXN05xd1/h3yOW46YOpT9t3Azw9fuPF3ye8xvKGKTZ+AhMi99rG+XGTT3sqS9rW56yb
fHLC7+iYY8Pz4vcN2f93eORSp46pCd0/kTE/2cpc0f0SPd4rmkd8Etctb6LHe0XznNDxmfWvOpx4zCNd3+jcJX6qV2KKi9+BOoFJ
5wk3e/6Ofomf6rnZCLlffDD1TaTurzHROafjvNH9N5gTTv6Y8NJe7hv/FDcZVxu6j/16rFve6/Yi5cr+W3xs9b6b6lqnxtbP+xxv
G3+qE5vtp7qT3bufY77o2DzN1TLKedIrkf2zzzT2J7GyydX1G2xHv+7zYu8bl7Kab9EtZZz8nP0mufr5k/q+T7msn8ac+md8ZV9t
douNzY/aqNue+Lq/fTrOG//gaMIvvvjiiy+++OKLL7744osvvvjiD+CXii+++OKLL7744osvvvjiiy+++OL38UvFF1988cUXX3zx
xRdffPHFF1988fv4peKLL7744osvvvjiiy+++OKLL774ffxSEb+1ruvB6Te4/a8M/jN9/7ZHwH+sP/0GvRu23xL5xT8fOQ+4pn+3
3664gb7bnHoBv5iB36AIzxRnPwGcn+oxgRj/E3G68Wx/5eCEP8n1vwI2e4Hpt0N/8cUX/1owD/uX/NxA+21efwrG/529TOJ318ME
+n1qlw3o96d0zN+q/LvY7LX9hu0T2Ee85HPa3OTf1lP88YlsL+0d6/ZXG/4kXuT6BNtcNOa2c0TjT87rG9fm4wnuU7OuffbJfuJP
2Z7xTnvdf9m59peK+NXn3GPs/PXm068/34zX7W7YeKjvtjdsXJtcBlwvatjhNQHDkwkKHv/kQbd9BZxdB27B8xM0D2j/A23UE+sn
C5/jnjb8J/hr/bv+kyTR8aUe6TvqHYcxW/cbficO/LMD/mmz9n3K/qqzgPM1viegk3/OouNE374C+0590vYn5LjIY67Cn/7pDUrL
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
T/P6yZ9zHj3NpebY+n7SXa7sq5/fyLO1tX3Xm/Ia23yZyszbdG25+jnt/qRr962NW57EJldz9bNtO29Ct9Ue3XfXm9D2Uce2U6N5
ur/mnXAq7/ZTn2/0m+rJq926/kmu5kKuTQZtNfUBcry93+qe7A5SLu8nrieZmmtaV/p566u5ekzF1MeE5uqxmLDx0ufJns1B3V9k
70p/NtJZLi4uLv6/Y1u8Ly4uLi4uLi4u/gX4knFxcXFxcXFxcXFxcXFxcfFzfMm4uLi4uLi4uLi4uLi4uLj4Ob5kXFxcXFxcXFxc
XFxcXFxc/BxfMh7Qf9HwnwD+Yfr2Vwv/avRfHfy7Mf11P8Bf4nvzF9Mv/j7wtw4mv57+Oi9jOf1hiX860GP6I4r8FUn0R6d/4prz
dwGbTPYS+Mb2l4svfoanOUbZ32X7k08g17SO/BU42cO/Nt/5T/hf27uIT5CXMXpay7BJ/lXnE564Li4u/jdAHHRaK/8KGHPlc8eZ
b8Bf6Yan9fF/f5ji138N8oHN72lR3w5wn+AUHEyY5MqN2v/Ko9tNaC7a9SbXz22DDTja27onnDg+tT+p8wAOz5+1/9TxJ9kM6J7+
IqLQ5p0P/O8WOn/DdCBrXxHdtnGSy8Wi8zdMciXX1k8Dn+qgFPv0f/OAfqex7JdSPQ8mbPLTD2X294ardUiu6b8v4r9e8K880r7b
bXCx73zxlou+e7xbp8Y2ptuLE/j9y5+brSfQJv/bH+F/dQHanhPgYS1uv2m9nsYQqEPKtL1MeToAbnK9bZ+A43f5BIBr69s1tfM3
nOaQOnZecwj/S5fkth3+8Oa/5wHTGt5+0HiSK3075cr/NuVJrgRjOdm5ubY51fUSbfPMbx4xtfG/EzORhy2e5mX+FzYnbP9VTmNb
W3r/eINcx3IcLSfv5AuJ9vcTNs6NAxm3st/JtfnEqf6prHku17msecA0F3PMOw46Yep76+NTuboe89GYp9s2Wi7nXXLyPM37Dcxt
UubRvmOgJyCDa0ufL4hZkIu+3sjWtn1CjnOj6z5h4+p6b/FfjiTDGfP/sJsW9X7e0A6mgcl3A2psg4AsuQl5T5n/72hzbQbL9ujH
BocDJDd5Jxs0KPf/Zms5Et0usQUibRNSt22cuLoMuU/y9eROPjmxk8HedEBsufr/Z7Qc3zA43Diaq+1OGcnxE9v/q7fJlXbXZ9/I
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
0PKe1kK5kMXxIuW94wf3Gy6fkyf5lO0tF1dtbhzCfdZ5yyVf41O5sLWc+qtrB3nGBycuy2jXMkyxFnU6T0w6kpf9W8d9eOOyjS+m
1UkflxcbbOeNlIu69AeXL886hhCk5hA9ZsL4tfNF84j0+Sc86YmOufeBbS3c/EE4h7PNd/QDWS7X1v6L7fOBwdYxHCwd6EvDP4h1
5g1wtYESTxsHSMdPOXpCiEnWbKN+tkVvkjrnIQ5sb3TcaDpfO56CgYYbIOi+lTd5Nt2bK/VKPXB20mmjba6WDdg+Hc1AraG9coH3
hYc2NwD1uk2k9B8S9y7I8qWc2m3CJJeLP/z6KPlcc8FtaK/0IeZQT3iQi0fzJDpYchwyGLG/p/GkL/RFJvpODvrpw3i3TyCTY619
sp+st9kr6+uf8GxrxmkchRtQ+65+0Hknm+kPyO8GMbV/o2Ny5JwGTz7QcKzhy41L+zC+b+XKQCTbf0dHZEmf6HLxZhzRkWvPHfLb
P/TbDc4hXxJxr8/68oK0rV0tF/agnQdsfYQrz/TD9Smo8KCvnTv4pS/50l8mUNc5pJ16/rydQ9SDy3UFOPb6sbp32wb27jnW4/dm
DCe5HcMup7+pPtCPs2/HvzmzTfNkXzlXgPtX52+xhMiXEqJ9QmzBvSBRD9n1IcvcH9X9xIV+jj9wnEjuGfpV+tyJs23Mfe5fjk/7
TUL5uXc+pj/CAadyOD+bp7mE/g13y3taC+XKsXQs1FP708cbLp9pK0/yKdtbLq6O1XSI+YQLqAcxQ8Y+OZ5vuEhZP9u9kcsybe98
04e7fo95QrnwAdfA7CM5cu2dYBvslDLR1r1Wzqd9w7q007fJI+UYCm06oX1J9Bmo0TzCPQN/6hhcoB/lp/UBoGNzTGshdTZ/ENhB
rtatOU/2kmviFVn+havJfCuK4aZALgExdTs/gSHaQG2sk9ODVIKEXHJObSdZkwuZuGL03Dx0UPLz+eT8CXAYxUAAABYGSURBVBdo
A7osO8kEMqjMvslX3uTZdAe2nbgod/EhLzeoCR3sJh9w0nBvsIr+zZNy5QIvv/rk+PTClkj/cfIgizKqX8s9TfJJLsZcXn0Uuz1t
kOqTPmRg7twSOdGbRzhWblxw8TzpgcynQzL9kGwrJ+3UP3lPwQ5lGUg7dpbzzNX5oG9MoF1ycU07Nbp9gnUrdWyQOm8DHG6yjn/X
0XanPoEvlnzGf9JHSd7rM82RfWovOVMOnvXZHtMGZSR1s33Xkev0xUl50ic2TP0kUkf6z/FHt95TTjrmHBLqTb6+ST68Jx3b9oxr
/moBWahjQOT4THAOce8coP8M3LiHi7KT71NGsi1951fI5D/p11zyuY8nSE97o+to5+HfPaYnWwFS59FGuyizvrrNIdfv7N91ozmz
n+YBjnEDnd1LGiebdV0Az8bV7RP6DLp2kJ/xk3PhJBdJmzm/Xdedn84lbTqtl4J+28b6Ss7JE5TfeTTtydRxvmYc1ZDLZ/rPX421
vKcYoLmwT+7LP+Gaxjz53nLlmppxCHAtfcsFnHfyWsaYkveWi8Q9Y+Y6qu87P09cW9n2iz3X3wnKpU5bH5TrY82xtXEeamv4szzL
Gl3XPOPVhnZ7A+pj9xyTN3tGw33R/Qx9jdVb9g3U6zh+WgvlBLl3JqjnGKZu9pMyPdkr2ybvVP6FKx86QMhAn5RKAlJ31kCRNlAb
K/ucoDO5yTuIOlNzkpojuZDJwElHUhfQb0C2QQSUWR/AO028k0wgF8Ds28VKO6nvyW621T7JBZSTui62k8wtV8sGDFKREXkyiGzY
Jhd4fY57r3B5fZqctus+Gtph0vMk19THSS7t1S8CLMsg8MQDkNVx9ifSJ1+0TeeZbwDmZmZd59LWdgLy+NM95hCyZfvUGe5uL2jj
Zph++R24ifkVc5qLJ1kmLjeNrR31cownJBdAPm2+YePTXviXAW/KoX/Iv/GkXAa6brRTvScugJ3gc33utaPR7bM/eHIOZTnPp3nT
UC7nkPnbXGqfyfrOIeRy78h5xL049QFyDk2+2tjKyVcerh5eez/KvWo7jMqFjjmHsCHP2F0+18htLHIc0VOfgL91eTOm7n0J13XL
5Tr56haT2J779jnLGs6NBjq7bjROPtF1Qe5LjW6fcLzVzzjCNYP25KsHZZts2BMZXA/hUEd9oveAE+jXX23kPsgzYwPvaQytm/J3
ubDMuKLLk4u6+jn5vrQipW1Oe3fKBdqf+vkTLtLkt/J9wiW2Nlt+c7GWYDPHizLl1G5vubgH+iJt0vef5JrKWMOm9U6f73zxZC/a
y+seus2flgve9G/6ynJ48iVNouuaN/mGY9AcDeSnLvq4puWYuP6/jc/kQAdT7plvYAyT2NZC6p7sjy76T49rj82Tvdq29Nt5q+3z
wU3RZ4zv4kxqJadgSDAwThaTgbVgAE3Uta8G/bhR5MKaMiRIzSEMvtpxSBoJznwG0+JPPjr4BTPLDEbk2ybPBNrks7ZJHd1Iu20j
beFBpGU1COu2E7pPdNeWLry9GDTaweFEJzdsJ1oeKDZQr2WacPIJkXLRL/ZyIWX8DCB/IhccydN+mKCO5crRfjlhWnTId9zp33nZ
bRtTIJNjjp4uqr3wNNrvWi7kfivXJzo+yfXEha6/S0d8Kjehbp9oHpBrzSf2ap6Wi+tbHSefQI721elQ05hsnwfjlMs2Ezf9Nw/Y
fLXlaDQPIP8k14bmOcn1HduTLxdy8fwk17beb/514oNrk0su10NSjx0gz/yJC5B6r3f/t7zbTDAuaS7bU5bjwP3mX61Htpn0FM1z
4krbTGgedSBRjr7aSNvib8g4HUQactHGOCTtAf8k3zaOwNhPGXofdJ00vur2YNtjE/iw8pCm9bm5Um4PDq5T6cdvuJC95aeMOh7m
0dHxabSO7bMi5/12qGku0fGYsSVyvdFxWsNpp90Y21Osk1zuHdZN2RzLU/zVusDTc5fxeOIBJ3shY8oJjK8ne7Rc+ph9TLJs84c2
yWWea2GD1BzCmJ1ryj3pTjlzsu0pXDdJrpnYh3bo4lhknU/ORUBfQraE63XXF5ShE/etm2MDyD/ZK7ne4AtXPvQA57PCJphU3UZg
5O58m7zW3cq3Psif2kyyimky2OaESYYpb+PsshNaJx028zbdG9k3bZonyzpvQvfZ7d7oij45DpMf8fyG6zt22JByKU/L8XY8n+R6
w9M2Ma99s9FtNi7QbRtd/6/icsPe0PX/F7mexrLrn7h+p1y/i+tJv0+4wEmuba59h+tTubrt/4Jcn3L9Lrm+6xNgKsu9Yyqf0PuP
sP0kY9fNNt9B8/xurkm/hOPZ+RPah6dxNf9Jro3zhE0X+nvDozwbzydc6niqm1xTn/rsp1xP+C5Xz4enePzENeGp7sleLduTb3X9
yVfVr/tqbHLbvvMt6zzzp7I3PtCgTXNtsoJNVtA8b/gmm8q1tZnwaf1sl+vMG/s557hv3RwbeTf9kqvzNnyxfVe4uLi4uLi4uLi4
uLi4uLj4DfiScXFxcXFxcXFxcXFxcXFx8XN8ybi4uLi4uLi4uLi4uLi4uPg5vmRcXFxcXFxcXFxcXFxcXFz8HF8y/vhLcNtfOvwp
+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
cXFx8XP8H1iAYapLYiYkAAAAAElFTkSuQmCC
]==],
        ["caret_down.png"] = [==[
iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/9hAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMA
AA7DAcdvqGQAAABsSURBVDhP7c4xEcJgEEThGwYBkYAACgREAnLiJgUyEIAQipQRQPdeir/J7CQRkOEr73bnrup8gNEdwDvzlxxU
1T0HK0e7Rn0Av7xu++CZ+U3AsFF+ZW6XegU+q/Kkdpk7pN6ALzCrfe7/TmUBxfd4hEem604AAAAASUVORK5CYII=
]==],
        ["caret_up.png"] = [==[
iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/9hAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMA
AA7DAcdvqGQAAABnSURBVDhP7cyxDUBwFMThF1EYwABKIxjHPoZRGkGpNIYByO80/okcohdfee/uRfy+TFIJjMAkqfb7K6DXAZgl
Fd55JKlN49OTznu3JFXAcvNgBRrvXwCDjxNg9n7mQUTkHpxsHnzADjzrdZOQajTRAAAAAElFTkSuQmCC
]==],
        ["menu_cmd.png"] = [==[
iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/9hAAAABmJLR0QA/wD/AP+gvaeTAAAACXBIWXMAAC4jAAAuIwF4pT92AAAA
k0lEQVQ4y2NgGGjA2D9p+n9KDGBhYGBgcHH3JKhw6oKNDNkJ/ii0uiQbxAXWVmZk2X702CmIC8xMjMkyoH/SdAYmSgMRxYD///8z
/P+PGabYxDAM+P//PwMjIyMDIyMjXAM+jVhdAI9bRkYUGp9hWA1AdwGyQVjTAUwRugZsGtHVsGBzOrHewukFkpNy/6TpA5cbATYt
NqH3QAgIAAAAAElFTkSuQmCC
]==],
        ["menu_help.png"] = [==[
iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/9hAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMA
AA7DAcdvqGQAAAC8SURBVDhPvdI9DgFBHIbxd8QBtlAoFMotFQ7hChIF3R7ALRRKh9BKFI6gUKhUJFqJQv+8CjT/FTaCX/nMVyYz
0i/YzoAJsAG2wAxoxXmSVIvBdsP2WpJSSiNJfUknSRvb7Ti/5H7a5EkfA8vYS4Ct7U7s92tdYi8Bith026Bu27FXBhTAKvZKgAFw
tJ3HsbdsD4H9p4ubwPnV85X+QdCTtEgpHeLAw8sNbGeSdrH/j+0c6MZeGTAF5rF/1RVuPoD3ZSwgGgAAAABJRU5ErkJggg==
]==],
        ["menu_palette.png"] = [==[
iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/9hAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMA
AA7DAcdvqGQAAAECSURBVDhPnZItUgNBEIW7qRwiggNERiIiEFSBwFC1AomIRHAABDdAIDgA+JUIoCIiOACCA0RERKyMgPoeYmeo
2c5CJXyu3+uf6p4xCwBTYK0AsAauY/4GwLukcY8+BR6i3kHSEGiibm2DGXAS9Q6SLvqmAPvAStIgentlIOnY3V9LLVGZ2aO7f0Wj
Q5oy7NGfi2N+AnXMMeAAeIt6BKiAjxyXKxyZ2UsRbwBUZnbr7mfRM2AuaRL1jKRDoJE0ip5Z2+Cp2POy9CRNgOVfA34AauA8xzsV
W9ugyS+xc7Gkcb5wepUGOI15vwJcAfeSRsAiXX17gFrSzb+KrW1wl37a1sXfgR4ILm3bDJAAAAAASUVORK5CYII=
]==],
        ["menu_setting.png"] = [==[
iVBORw0KGgoAAAANSUhEUgAAABAAAAAQCAYAAAAf8/9hAAAAAXNSR0IArs4c6QAAAARnQU1BAACxjwv8YQUAAAAJcEhZcwAADsMA
AA7DAcdvqGQAAAGWSURBVDhPfZKhT5tRFMXP+1LxiYqKigpIKpmrmKhAsASBYMn+CORkxcTEHAJRUYGsRExWIiYQCEgQkCAggQSB
QLCEJpsgvzPR+8rrl7Cr3nvn3HPvPfdJ7wRwBLwAf4Bj23WTI0lV80GSbG9IGqaU1lNKHyR1bG81eSoFgB3bfS0EBpKuUkq/U0r3
ks5TSoPgrdn+stIR8B24BJ6AU+DJ9nbGbW8Ad4E9AxfANIN94DGUa9ubtrtL9TeRdmBt223g0faWbH8DfjbILWAUlS5t/7DdKjnA
GJjIdi/aHxfgCDgDhsBHYAYcNPCHMHvRHnBtezMIF8AwJ9juAM9x7kdyT8UW/kqa227HvZY0zwKB5xFqSa9LPKoflz4A+8AsDKuB
w6Xrb/Of2e5lE2elSZE0iZW9ANOiuywyBcayPYi9dwJYK4ll5LljSzfAbtIiaSJpIKkjqRszfqqq6jYSurZPAp9LupX0WlXV56zc
Ar7m/w7sAUe5MnAA7Md5CIyaI61EfN3rfAd+AburrP9EdHTqCOAme9SMf0fCuOByV/nZAAAAAElFTkSuQmCC
]==],
        ["selawk.ttf"] = [==[
AAEAAAAPAIAAAwBwRFNJR/BUPiYAAJHkAAAa3EdERUYEAAO/AAB7eAAAAEpHUE9TiWlNsgAAe8QAABFMR1NVQnN0itEAAI0QAAAE
1E9TLzJITbmgAAABeAAAAGBjbWFwIvL3TAAAB1gAAAYGZ2FzcAABAAwAAHtsAAAADGdseWbs16NGAAAQJAAAZKRoZWFkB+7eqQAA
APwAAAA2aGhlYQ4wA84AAAE0AAAAJGhtdHh/ymRtAAAB2AAABYBsb2NhpnKNCAAADWAAAALCbWF4cAFwALIAAAFYAAAAIG5hbWWJ
OVZqAAB0yAAABoRwb3N0/7gAMgAAe0wAAAAgAAEAAAABAo8D4XlpXw889QABCAAAAAAA0US8UwAAAADRUtV8/OD9lwliB7gAAAAH
AAIAAAAAAAAAAQAAB+v+UQAACa784PpuCWIAAQAAAAAAAAAAAAAAAAAAAWAAAQAAAWAAZAAHAE0ABAAAAAAAAAABAAAAAAAAAAMA
AQAEBE8BkAAFAAAFMwTMAAAAmQUzBMwAAALMADICSAgFAgsFAgQCBAICAwAAAAcAAAAAAAAAAAAAAABNUyAgAEAADSEiBdP+UQEN
CKICAiAAAJMAAAAABAAFmgAAACAAAwUqAAACMQAABSkAGAUpABgFKQAYBSkAGAUpABgFKQAYBSkAGAUpABgFKQAYBSkAGAbiABgE
lgC8BPQAXQT0AF0E9ABdBPQAXQT0AF0FnAC7BZwAXQWcALsFnABdBAwAvAQMALwEDAC8BAwAvAQMALwEDAC8BAwAvAQMALwEDAC8
A+gAvAV9AF8FfQBfBX0AXwV9AF8FrgC8Ba4AHAIhALwE/AC8AiEAuwIh/8gCIf/YAiEAmQIh/9ECIf/WAiEAbgLbAEUEpAC8BKQA
vAPEALwDxAC6A8QAvAPEALwDxAC8A8QAIQcvALwF/AC8BfwAvAX8ALwF/AC8BfwAvAX8ALwGCABcBggAXAYIAFwGCABcBggAXAYI
AFwGCABcBggAXAYIAFwHcgBcBHsAvgR7AL4GCABcBMkAvgTJAL4EyQC+BMkAvgRAAFAEQABQBEAAUARAAFAEQABQBDEAKQQxACkE
MQApBDEAKQQxACkFfwCpBX8AqQV/AKkFfwCpBX8AqQV/AKkFfwCpBX8AqQV/AKkE+AAQB3kAGQd5ABkHeQAZB3kAGQd5ABkEuAAb
BGwAEwRsABMEbAATBGwAEwRsABMEkAA1BJAANQSQADUEkAA1BBIAWwQSAFsEEgBbBBIAWwQSAFsEEgBbBBIAWwQSAFsEEgBbBBIA
WwaoAFsEtACnA7IAXwOyAF8DsgBfA7IAXwOyAF8EtgBjBHkAYAVlAGMEtgBjBC8AYAQvAGAELwBgBC8AYAQvAGAELwBgBC8AYAQv
AGAELwBgAoEANAS2AGMEtgBjBLYAYwS2AGMEhwClBIcAHgHwAIsB8ACmAfAAjgHw/94B8P+/AfAAgAHw/8ID9gCLAfD/gQHwAEAB
8P9kAfD/ZAP6AKYD+gCmAfAApgHwAJADEQCmAfAANAKFAKYCMQAWBuQApQSHAKUEhwClBIcApQSHAKUEhwClBIcApQSwAF8EsABf
BLAAXwSwAF8EsABfBLAAXwSwAF8EsABfBLAAXwdsAGAEtACnBLQApwS2AGMCyACnAsgApwLIAEsCyAA2A2UAVgNlAFYDZQBWA2UA
VgNlAFYEWgCmArYAKwK2ACsDhQArArYAKwK2ACsEhwCQBIcAkASHAJAEhwCQBIcAkASHAJAEhwCQBIcAkASHAJAD1QAQBcgAGAXI
ABgFyAAYBcgAGAXIABgDrAAbA98ADwPfAA8D3wAOA98ADwPfAA8DngA1A54ANQOeADUDngA1BFAAVQRQANUEUABsBFAAiwRQAA0E
UACCBFAAbwRQAGIEUABcBFAAVgdyAIIHQAB4B54AjQLPAGkC7gBiAu4AgwNWAFcDCP/mAbwAbwNAAKQBvABbAbwAJwXdAIkCRgCz
AkYAsgS6ABgBvABvA5YAfAOWAHcDIwCjAdcAowG8ACcDHgABA1IAMgJqAFwCagBCAmoAyAJqADUCagCUAmoAUggAAAAEAAAAAzMA
kAMzAJAEDABcBAwASAKHAFwChwAqAwQAJwMEAFUDBABdAdUAVQHVAFkB1QAnAMcAAARQALgEcgBkBFAAZARQAGYEUABUBFAAUARQ
AEUFeQDRBXkA6AV5AOgFeQEQBXkBEAV5AOgEngCkBXkBDAaMAFAJrgBQBXkA6AV5AOgB6gCsAeoArAekAKwGZwB3A6oAVAcfAKIH
HwCiA5YAVgYvAEwDBABsBXkA5gMAADADAAAwAAD+OgAA/bcAAP1uAAD+3AAA/WQAAP5rAAD+0gAA/RgAAP67AAD+QQAA/agAAPzg
AAD+zQAA/hQAAAAcAAAAXQAA/XEAAP8QAkIAcwJuACUC+ABmAaQAMwL4AFwDUABoAZwAVwIlAGYCmABAA1IAMgF7AEgCPgBSArIA
IwHHAFkAAAADAAAAAwAAAhQAAQAAAAAAHAADAAEAAAIUAAYB+AAAAAkA9wABAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAQEAAQYBAgEiAS8BNgEHAQ8BEAD5ATEA/gETAQMBCQDpAOoA6wDsAO0A7gDvAPAA8QDyAP0BCAErASkB
KgEEATUAAgANAA4AEwAXACAAIQAlACcAMAAxADMAOQA6AEAASgBMAE0AUQBWAFsAZABlAGoAawBwAQ0A+gEOAT0BCgFZAHQAfwCA
AIUAiQCSAJMAlwCZAKMApQCnAK0ArgC0AL4AwADBAMUAywDQANkA2gDfAOAA5QELATMBDAEnAAAABgAKABEAGAA/AEMAXgB1AHkA
dwB4AH0AfACDAIoAjwCMAI0AmwCfAJwAnQCzALUAuAC2ALcAvADRANQA0gDTAT4BPAEgASUBOgD8ATcAygE5ATgBOwFSAVcAAAAM
AEcAAAEyAAAAAAEmAS0AAAAAAAAAAAAAAAAAAAAAAH4AuwEFAQEBLAAAASQAAAAAARUBFgD/AAAABwALAEgASQC9ARIBEQEaARsB
HAEdASgAAADjAG4AAAEjARcBGAAAAAABPwD7AR4BGQEwAAUAGgADABsAHQApACoAKwAtAEEAQgAAAEQAXABdAF8AmgFWAV4BWwFT
AVgBXQFVAVoBXAFUAAQD8gAAAFYAQAAFABYADQAvADkAfgCpALkBBwETARsBIwEnASsBMwE3AUgBTQFbAWcBawF+AZICGwI3AscC
3QMEAwgDDAMSAygDNh6FHvMgFCAaIB4gIiAmIDAgOiCsISL//wAAAA0AIAAwADoAoQCrALsBCgEWAR4BJgEqAS4BNgE5AUoBUAFe
AWoBbgGSAhgCNwLGAtgDAAMGAwoDEgMmAzUegB7yIBMgGCAcICAgJiAwIDkgrCEi//8BEgAAALkAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAA/5IAAP5tAAAAAAAAAAAAAP40AAAAAAAAAAAAAOEEAAAAAODZ4QDg3uB34BkAAQAAAFQAAABwAPgBCAEk
AbwBzgHYAeIB5AHmAfAB8gIQAhYCLAI+AkAAAAJeAAACYgJkAm4CdgJ6AAACfAKAAoICjAKOAAACjgKSAAAAAAAAAAAAAAAAAAEB
AAEGAQIBIgEvATYBBwEPARAA+QExAP4BEwEDAQkA/QEIASsBKQEqAQQBNQACAA0ADgATABcAIAAhACUAJwAwADEAMwA5ADoAQABK
AEwATQBRAFYAWwBkAGUAagBrAHABDQD6AQ4BPQEKAVkAdAB/AIAAhQCJAJIAkwCXAJkAowClAKcArQCuALQAvgDAAMEAxQDLANAA
2QDaAN8A4ADlAQsBMwEMAScBAQEgASUBIQEmATQBOgFXATgBFQEsARQBOQFbATwBMgD3APgBUgEtATcA+wFVAPYBFgD0APMA9QEF
AAcAAwAFAAsABgAKAAwAEQAdABgAGgAbAC0AKQAqACsAFAA/AEQAQQBCAEgAQwEuAEcAXwBcAF0AXgBsAEsAygB5AHUAdwB9AHgA
fAB+AIMAjwCKAIwAjQCfAJsAnACdAIYAswC4ALUAtgC8ALcBKAC7ANQA0QDSANMA4QC/AOMACAB6AAQAdgAJAHsADwCBABIAhAAQ
AIIAFQCHABYAiAAeAJAAHACOAB8AkQAZAIsAIgCUACQAlgAjAJUAJgCYAC4AoQAvAKIALACaACgAoAAyAKYANACoADYAqgA1AKkA
NwCrADgArAA7AK8APQCxADwAsAA+ALIARgC6AEUAuQBJAL0ATgDCAFAAxABPAMMAUgDGAFQAyABTAMcAWQDOAFgAzQBXAMwAYQDW
AGMA2ABgANUAYgDXAGcA3ABtAOIAbgBxAOYAcwDoAHIA5wBVAMkAWgDPAVYBVAFTAVgBXQFcAV4BWgFJAUABRAFQAUsBQQFIAUcB
TQFKAUIBRQFDAUwBTwFOAGkA3gBmANsAaADdAG8A5AESAREBGgEbARkBPgE/APwAAAAAAAAAAAAoAFYAkgDGARABPgFsAagB9gI+
AmQCnALQAwwDTAOYA94EBgQSBEYEUgRqBIoErgTSBQ4FOAVYBXgFqAW+BfYGRAaIBtIG6gcUByIHLgdCB1oHigeoB7wH0Af0CAoI
KghUCGQIfAiICKQIsAjMCQIJLAleCZQJzAoCCk4KiArICwwLaAuoC/AMMAyADNoNHA1CDWoNrg3aDg4OSA5+Dr4PBg9SD6gP9BAI
ECQQQhBqEIoQqBDOEPgROhFgEYwRshHmEiwSSBKCEsQTChNmE6YT1hP4FCAUTBSQFLgU0BTwFRQVPhWIFZQVoBWsFbgVxBXQFioW
NhZCFrQW6hcWFyIXLhduF3oXtBgAGAwYUBiIGJQYoBisGLgYxBjQGNwZJhlQGY4ZmhmmGbIZ1BoAGh4aLBo4GkQaUBpcGmgadBqA
GpAauBrOGu4a+hsIGxQbIBssGzgbUhuMG7AbvBvIG9QcBBwQHEIcThxaHGYcchx+HIoc1BzgHUAddh2uHeId/B4IHhQeIB5YHmQe
cB68HsgfIh9IH3gfhB/CH84f9iACIA4gGiAmIDIgPiB8IIggpiDiIO4g+iEGIRIhMiFaIWYhciF+IYohoiGuIbohxiH+IhIiRiKC
IqAi0iMWIyojhiPEJA4kQCSeJLIk6CUmJUolWiVwJY4ltCXGJdYl9CX+JjomUCaQJpomria8JuAm7Cb2JyAnLCc+J0onaCd0J4In
kCeeJ6YnxifoJ/woCCgUKDQoVChoKHIoeih6KLIo9ilIKYwpvCnyKiQqTip6Ko4qpiqyKsIq7isQK3YsCiwiLEIsUCxkLOotTi1u
LcwuKC6SLrwu7i8ELyAvTC9aL3YviC+oL7ovzi/gMAowIjAwMEYwVDBwMJwwqjC4MOAw7jD8MRgxKjFIMVoxhDGcMaoxwDHOMeoy
FjI+MlIAAAACABgAAAUUBZoABwARAAABIQMjATMBIwMBJiYnIwYGBwMD5v1ecbsCJq4CKLqs/vwEDgUEAhIE/QE4/sgFmvpmAc8C
vRA5Fw9ICf1DAAAAAAMAGAAABRQHIgADAAsAFQAAASM3MwMhAyMBMwEjAwEmJicjBgYHAwLwsd/YEP1ecbsCJq4CKLqs/vwEDgUE
AhIE/QZcxvoW/sgFmvpmAc8CvRA5Fw9ICf1DAAAAAwAYAAAFFAcIAA0AFQAfAAAAJiczFhYzMjY3MwYGIwEhAyMBMwEjAwEmJicj
BgYHAwIMmAagBUU6OEgHogudgwFW/V5xuwImrgIouqz+/AQOBQQCEgT9BjRvZSksLShlb/sE/sgFmvpmAc8CvRA5Fw9ICf1DAAAA
AwAYAAAFFAcmAAYADgAYAAABIyUzBSMnASEDIwEzASMDASYmJyMGBgcDAgO3AROFARTAmgFI/V5xuwImrgIouqz+/AQOBQQCEgT9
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
hP7p4PH+04+SATP3l/2AMnb+7bv+0v6Jsq4BbwEnARMBV6L9AXZBMnpCa4A1YD8BUf95AQFgZjJUMD6CYV6LSkdmeG4NC6QODMC+
/uB1eBbTzeoBI4qV/sX8/v7FlTxCeUtEswF6AS8BLAF1saT+pf7p/mQ2ZEEJHB9LQitCJQAAAwB3/9YGTQWzACYANABAAAAFJCcG
BCMiJiY1NDY2NyY1NDY2MzIWFhUUBgYHFhc2NjcXBgYHFhcAFz4CNTQmJiMiBgYVEjY3JicGBhUUFhYzBhn+7fB2/wB6ecVxWo9n
eWOta2SjXWafc4jUUosydS+JVc/2+6tiZoRTNl46O183pq1W45iBh1CLVSpfjmhyYKZnXoxjMLqoa69kYappYJZwO5eKX+uDTIDp
YHhdA0uXLlFuST5lOj9vRPxAT0mYsUN4Tz1iOAABAFQAAANCBZoAEQAAASImJjU0NjYzIRUjESMRIxEjAYBViU5EdUcB7oBqbGwD
h0Z5TEx5Q2f6zQUz+s0AAAAAAwCi/98GfQW7AA8AHwA6AAAEJAI1NBIkMzIEEhUUAgQjNiQSNTQCJCMiBAIVFBIEMy4CNTQ2Nhc2
FhcHJiMiBhUUFjMyNjcXBgYjAsT+p8nJAVnMywFYysr+qMupAROdnf7uqar+7Z6eAROpaL1jZcKIRokwIm1vkYKVjTtcSSxJmUYh
yQFZzMwBWcnK/qjMzP6oyougAResrAEYoKD+6Kys/umgqWrGiIfJbQEBGheQMJWTmpYXHIQcHwAEAKL/3wZ9BbsADwAfAC0ANQAA
AAQSFRQCBCMiJAI1NBIkMxIkEjU0AiQjIgQCFRQSBDMABgcTIwMjESMRMzIWFQUzMjY1NCMHBFsBWMrK/qjLzP6nyckBWcypAROd
nf7tqan+7Z6eAROpAQ5TSt6vzDKJ5ICR/pQ9TFaVSgW7yv6ozMz+qMrJAVnMzAFZyfqvoAEXrKwBGKCg/uisrP7poALIeR7+wAEm
/toDFnpxhTc2gwEAAAAAAgBW/78DAQXeADYAQwAAABYXFAYjJiYnNxYWFz4CNzQmJicuAjU2NjcmJic2NjMyFhcHJiYjBgYHFBYW
Fx4CFRQGByQWFhc2NjcmJicGBgcCwT8BualLrVE2TZA2P18yATZQRlpxUAFPS0hSAQKyoUqNNzk3cC5cWgQzTENacFE9O/6hMkpC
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
ABsAABImJjU0NjYzMhYWFRQGBiM2NjU0JiMiBhUUFjPjXDU3Xzs5XTU3YDstNzcpJzU1JwSYMlc1OFo0Mlg2N1ozZjUnKDU1KCc1
AAABACMEqwKkBZ4AGAAAACYnJiYjIhUjNDYzMhYXFhYzMjUzFAYGIwHORDMqORtEcmFVJDwsKDgfSnYsUDYEqxsbFxddbIAaGhkY
YEZsPAAAAAEAWQPFAUYFsQAHAAATNjY1MxQCB1ksIaBBNwQLfbB5fP7zYwAAAAAAABwBVgABAAAAAAAAAK8AAAABAAAAAAABAAcA
SgABAAAAAAACAAcArwABAAAAAAADAA8AtgABAAAAAAAEAAcASgABAAAAAAAFAAwAxQABAAAAAAAGAA8A0QABAAAAAAAHADsA4AAB
AAAAAAAIABUABwABAAAAAAAJAAoBGwABAAAAAAALACMBJQABAAAAAAAMACMBJQABAAAAAAANAEwBSAABAAAAAAAOACYBlAADAAEE
CQAAAV4BugADAAEECQABAA4CTgADAAEECQACAA4DGAADAAEECQADAB4DJgADAAEECQAEAA4CTgADAAEECQAFABgDRAADAAEECQAG
AB4DXAADAAEECQAHAHYDegADAAEECQAIACoByAADAAEECQAJABQD8AADAAEECQALAEYEBAADAAEECQAMAEYEBAADAAEECQANAJgE
SgADAAEECQAOAEwE4qkgMjAxNSBNaWNyb3NvZnQgQ29ycG9yYXRpb24gKHd3dy5taWNyb3NvZnQuY29tKSwgd2l0aCBSZXNlcnZl
ZCBGb250IE5hbWUgU2VsYXdpay4gU2VsYXdpayBpcyBhIHRyYWRlbWFyayBvZiBNaWNyb3NvZnQgQ29ycG9yYXRpb24gaW4gdGhl
IFVuaXRlZCBTdGF0ZXMgYW5kL29yIG90aGVyIGNvdW50cmllcy5SZWd1bGFyU2VsYXdpayBSZWd1bGFyVmVyc2lvbiAxLjAxU2Vs
YXdpay1SZWd1bGFyU2VsYXdpayBpcyBhIHRyYWRlbWFyayBvZiB0aGUgTWljcm9zb2Z0IGdyb3VwIG9mIGNvbXBhbmllcy5BYXJv
biBCZWxsaHR0cDovL3d3dy5taWNyb3NvZnQuY29tL3R5cG9ncmFwaHlUaGlzIEZvbnQgU29mdHdhcmUgaXMgbGljZW5zZWQgdW5k
ZXIgdGhlIFNJTCBPcGVuIEZvbnQgTGljZW5zZSwgVmVyc2lvbiAxLjEuaHR0cDovL29wZW5zb3VyY2Uub3JnL2xpY2Vuc2VzL09G
TC0xLjEAqQAgADIAMAAxADUAIABNAGkAYwByAG8AcwBvAGYAdAAgAEMAbwByAHAAbwByAGEAdABpAG8AbgAgACgAdwB3AHcALgBt
AGkAYwByAG8AcwBvAGYAdAAuAGMAbwBtACkALAAgAHcAaQB0AGgAIABSAGUAcwBlAHIAdgBlAGQAIABGAG8AbgB0ACAATgBhAG0A
ZQAgAFMAZQBsAGEAdwBpAGsALgAgAFMAZQBsAGEAdwBpAGsAIABpAHMAIABhACAAdAByAGEAZABlAG0AYQByAGsAIABvAGYAIABN
AGkAYwByAG8AcwBvAGYAdAAgAEMAbwByAHAAbwByAGEAdABpAG8AbgAgAGkAbgAgAHQAaABlACAAVQBuAGkAdABlAGQAIABTAHQA
YQB0AGUAcwAgAGEAbgBkAC8AbwByACAAbwB0AGgAZQByACAAYwBvAHUAbgB0AHIAaQBlAHMALgBSAGUAZwB1AGwAYQByAFMAZQBs
AGEAdwBpAGsAIABSAGUAZwB1AGwAYQByAFYAZQByAHMAaQBvAG4AIAAxAC4AMAAxAFMAZQBsAGEAdwBpAGsALQBSAGUAZwB1AGwA
YQByAFMAZQBsAGEAdwBpAGsAIABpAHMAIABhACAAdAByAGEAZABlAG0AYQByAGsAIABvAGYAIAB0AGgAZQAgAE0AaQBjAHIAbwBz
AG8AZgB0ACAAZwByAG8AdQBwACAAbwBmACAAYwBvAG0AcABhAG4AaQBlAHMALgBBAGEAcgBvAG4AIABCAGUAbABsAGgAdAB0AHAA
OgAvAC8AdwB3AHcALgBtAGkAYwByAG8AcwBvAGYAdAAuAGMAbwBtAC8AdAB5AHAAbwBnAHIAYQBwAGgAeQBUAGgAaQBzACAARgBv
AG4AdAAgAFMAbwBmAHQAdwBhAHIAZQAgAGkAcwAgAGwAaQBjAGUAbgBzAGUAZAAgAHUAbgBkAGUAcgAgAHQAaABlACAAUwBJAEwA
IABPAHAAZQBuACAARgBvAG4AdAAgAEwAaQBjAGUAbgBzAGUALAAgAFYAZQByAHMAaQBvAG4AIAAxAC4AMQAuAGgAdAB0AHAAOgAv
AC8AbwBwAGUAbgBzAG8AdQByAGMAZQAuAG8AcgBnAC8AbABpAGMAZQBuAHMAZQBzAC8ATwBGAEwALQAxAC4AMQADAAAAAAAA/7UA
MgAAAAAAAAAAAAAAAAAAAAAAAAAAAAEAAgABAAD//wAKAAEAAAAMAAAAAAAiAAIAAwACAOgAAQFAAU0AAwFQAVEAAwABAUAAEQAC
AAIAAgABAAIAAQACAAIAAgACAAIAAgAAAAIAAAAAAAIAAAABAAAACgC0AboAAkRGTFQADmxhdG4AHAAEAAAAAP//AAIAAAAKADQA
CEFaRSAAPkNBVCAASENSVCAAUktBWiAAXE1PTCAAZlJPTSAAcFRBVCAAelRSSyAAhAAA//8AAgABAAsAAP//AAIAAgAMAAD//wAC
AAMADQAA//8AAgAEAA4AAP//AAIABQAPAAD//wACAAYAEAAA//8AAgAHABEAAP//AAIACAASAAD//wACAAkAEwAUbWFyawB6bWFy
awCAbWFyawCGbWFyawCMbWFyawCSbWFyawCYbWFyawCebWFyawCkbWFyawCqbWFyawCwbWttawC2bWttawC+bWttawDGbWttawDO
bWttawDWbWttawDebWttawDmbWttawDubWttawD2bWttawD+AAAAAQAAAAAAAQAAAAAAAQAAAAAAAQAAAAAAAQAAAAAAAQAAAAAA
AQAAAAAAAQAAAAAAAQAAAAAAAQAAAAAAAgABAAIAAAACAAEAAgAAAAIAAQACAAAAAgABAAIAAAACAAEAAgAAAAIAAQACAAAAAgAB
AAIAAAACAAEAAgAAAAIAAQACAAAAAgABAAIAAwAIABAAGAAEAAAAAQAYAAYBAAABDgQABgIAAAEOMAABDwgPGAAEAAwATgAQAAIH
dgACB3wAAgeCAAEHagACB4gAAQdwAAIHjgACB5QAAgeaAAIHoAACB6YAAgesAAAHZAACB7IAAge4AAMHvgDkB4IHiAeODaAHggeI
B5QNoAeCB4gHmg2gB4IHiAegDaAHggeIB6YNoAeCB4gHrA2gB4IHiAeyDaAHggeIB44NoAeCB4gHuA2gB4IHiAe+DaAHxAfKB9AN
oA2gB9wH1g2gDaAH6AfiDaANoAfoB+4NoA2gB+gH9A2gDaAH+gfiDaANoAfoCAANoA2gCAYIDA2gDaAIBggMDaANoAgGCBINoA2g
CAYIDA2gCBgIHggkDaAIGAgeCCoNoAgYCB4IMA2gCBgIHgg2DaAIGAgeCDwNoAgYCB4IQg2gCBgIHghIDaAIGAgeCE4NoAgYCB4I
JA2gDaAIWghUDaANoAhmCGANoA2gCGYIbA2gDaAIcghgDaANoAhmCHgNoA2gCH4IhA2gDaAIfgiEDaAIigiQCJYNoAiKCJwIog2g
CIoIkAioDaAIigiQCK4NoAiKCJAItA2gCIoIkAi6DaAIigiQCMANoAiKCJAIxg2gCIoIkAiWDaANoAjSCMwNoA2gCN4I2A2gDaAI
5AjYDaANoAj2COoI8A2gCPYI/AjwDaAI9gjqCPANoAkCCOoI8A2gCPYI6gjwDaAI9gjqCPANoAkOCQgNoA2gCRoJFA2gDaAJGgkg
DaANoAkaCSYNoA2gCSwJFA2gDaAJGgkyDaANoAlECTgJPg2gCUQJSgk+DaAJRAlQCT4NoAlECVYJPg2gCUQJXAk+DaAJRAk4CT4N
oAlECWIJPg2gCUQJOAk+DaAJRAloCT4Jbgl0CXoNoA2gCYYJgA2gDaAJhgmADaANoAlECYwJPg2gCZgJkg2gDaAJmAmeDaANoAmY
CaQNoA2gCaoJkg2gDaAJtgmwDaANoAm2CbwNoA2gCbYJwg2gDaAJyAmwDaANoAnOCbANoA2gCdQJ2g2gDaAJ1AnaDaANoAnUCeAN
oA2gCeYJ2g2gDaAJ7AnaDaAJ8goECfgJ/gnyCgQKCgn+CfIKBAoQCf4J8goEChYJ/gnyCgQKHAn+CfIKBAn4Cf4J8goECiIJ/gny
CgQJ+An+CfIKBAooCf4NoAo0Ci4NoA2gCkAKOg2gDaAKQApGDaANoApACkwNoA2gCkAKUg2gDaAKQApYDaANoApkCl4NoA2gCnAK
ag2gDaAKcAp2DaANoApwCnwNoA2gCnAKgg2gDaAKcAqIDaANoAqUCo4NoA2gCpQKmg2gDaAKlAqgDaANoAqUCqYNoAqsCrIKuA2g
CqwKsgq+DaAKrAqyCsQNoAqsCrIKyg2gCqwKsgrQDaAKrAqyCtYNoAqsCrIK3A2gCqwKsgq4DaAKrAqyCuINoAqsCrIK6A2gCqwK
7gr0DaANoAsACvoNoA2gCwwLBg2gDaALDAsSDaANoAsMCxgNoA2gCx4LBg2gDaALDAskDaANoAs2CyoLMA2gCzYLKgswDaALNgsq
CzALPAtCC0gNoAs8C0ILTg2gCzwLQgtUDaALPAtCC1oNoAs8C0ILYA2gCzwLQgtmDaALPAtCC2wNoAs8C0ILcg2gCzwLQgtIDaAN
oAt+C3gNoA2gCzYLKg2gDaALNguEDaANoAs2C4oNoA2gCzYLkA2gDaALlgucDaANoAuWC5wNoAuiC6gLrg2gC6ILqAuuDaALoguo
C7QNoAuiC6gLug2gC6ILqAvADaALoguoC8YNoAuiC6gLzA2gC6IL0gvYDaALoguoC94NoAuiC6gLxg2gDaALqAuuDaANoAuoC64N
oA2gC+oL5A2gDaAL8AvkDaANoAuoC/YL/A2gC6gMAgv8DaALqAv2C/wNoAwIC/YL/A2gC6gL9gv8DaAMDgwUDBoNoAwmDCANoA2g
C5YLnA2gDaALlgwsDaANoAuWDDINoA2gDDgLnA2gDaALlgucDaANoAuWDD4NoA2gDFAMRAxKDaAMUAxWDEoNoAxQDFwMSg2gDFAM
YgxKDaAMUAxoDEoNoAxQDEQMSg2gDFAMbgxKDaAMUAxEDEoNoAxQDHQMSgyADHoMhgyMDaALAAr6DaANoAsACvoNoA2gCzYLKg2g
DaAMmAySDaANoAyYDJ4NoA2gDJgMpA2gDaAMqgySDaANoAy2DLANoA2gDLYMvA2gDaAMtgzCDaANoAzIDLANoA2gDM4MsA2gDaAM
4AzUDNoNoAzgDNQM2g2gDOAM1AzaDaAM5gzUDNoNoAzsDNQM2gzyC5YLnAz4DPILlgwsDPgM8guWDP4M+AzyC5YNBAz4DPILlg0K
DPgM8guWC5wM+AzyC5YNEAz4DPILlgucDPgM8guWDRYM+A2gDSINHA2gDaANLg0oDaANoA0uDTQNoA2gDS4NOg2gDaANLg1ADaAN
oA0uDUYNoA2gDVINTA2gDaANXg1YDaANoA1eDWQNoA2gDXANag2gDaANXg12DaANoA1eDXwNoA2gDYgNgg2gDaANiA2ODaANoA2I
DZQNoA2gDYgNmg2gAAH/kQAKAAH/OQAAAAH/LwAAAAH+pAPOAAH+ygPOAAH+hwPOAAH+fgPOAAH/KwPOAAH+UQPOAAH/MwPOAAH/
dwPOAAH+XgPOAAH+VwPOAAH+4gPOAAH+sgPOAAH/agPOAAEEpQAKAAEClQAAAAEClQVoAAECoAekAAEClwdYAAEClweoAAEClwch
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
AAH+tAWyAAIAAgFAAU0AAAFQAVEADgACAAQAAgA9AAAAPwCFADwAhwDJAIMAywDoAMYAAQACAUMBRQABAAwBQAFBAUIBRAFGAUcB
SAFJAUoBSwFNAVAAAQALAUABQQFCAUQBRgFHAUgBSQFLAU0BUAABAAAACgDaAsQAAkRGTFQADmxhdG4AHgAEAAAAAP//AAMAAAAL
AB0ANAAIQVpFIABCQ0FUIABQQ1JUIABeS0FaIABsTU9MIAB6Uk9NIACIVEFUIACWVFJLIACkAAD//wAEAAEACgAMAB4AAP//AAQA
AgANABUAHwAA//8ABAADAA4AFgAgAAD//wAEAAQADwAXACEAAP//AAQABQAQABgAIgAA//8ABAAGABEAGQAjAAD//wAEAAcAEgAa
ACQAAP//AAQACAATABsAJQAA//8ABAAJABQAHAAmACdhYWx0AOxhYWx0APRhYWx0APxhYWx0AQRhYWx0AQxhYWx0ARRhYWx0ARxh
YWx0ASRhYWx0ASxhYWx0ATRjY21wATxmcmFjAUJmcmFjAUhmcmFjAU5mcmFjAVRmcmFjAVpmcmFjAWBmcmFjAWZmcmFjAWxmcmFj
AXJmcmFjAXhsb2NsAX5sb2NsAYRsb2NsAYpsb2NsAZBsb2NsAZZsb2NsAZxsb2NsAaJsb2NsAahzdXBzAa5zdXBzAbRzdXBzAbpz
dXBzAcBzdXBzAcZzdXBzAcxzdXBzAdJzdXBzAdhzdXBzAd5zdXBzAeQAAAACAAAAAQAAAAIAAAABAAAAAgAAAAEAAAACAAAAAQAA
AAIAAAABAAAAAgAAAAEAAAACAAAAAQAAAAIAAAABAAAAAgAAAAEAAAACAAAAAQAAAAEAAgAAAAEADAAAAAEADAAAAAEADAAAAAEA
DAAAAAEADAAAAAEADAAAAAEADAAAAAEADAAAAAEADAAAAAEADAAAAAEACgAAAAEAAwAAAAEACQAAAAEABgAAAAEABQAAAAEABAAA
AAEABwAAAAEACAAAAAEACwAAAAEACwAAAAEACwAAAAEACwAAAAEACwAAAAEACwAAAAEACwAAAAEACwAAAAEACwAAAAEACwAPACAA
KAAwADoARABMAFQAXABkAGwAdAB8AIQAjACUAAEAAAABASYAAwAAAAEBNAAGAAAAAgBsAH4ABgAAAAIAiACcAAEAAAABAKYAAQAA
AAEApAABAAAAAQCiAAEAAAABAKAAAQAAAAEAngABAAAAAQCcAAEAAAABAJoAAQAAAAEAmAAEAAAAAQCWAAEAAAABAN4ABAAAAAEA
3AADAAAAAQDyAAEA+gABAAAADQADAAAAAQDgAAIBBADoAAEAAAANAAMAAAACAPwBAgABAPwAAQAAAA4AAwAAAAIA9ADuAAEA9AAB
AAAADgABAOYAAQABAOAAAQABAOYABQABAOAABQABANoABQABANQABQABAM4ABQABAM4ADAABANIAAgAKACAAAgAGAA4A8wADAQkA
6wD0AAMBCQDtAAEABAD1AAMBCQDtAAIArgAIAFUAWgCkAMkAzwD2APcA+AABAIAAAQAIAAIAmgCeAAEAJAABAAEAmAACAAoAFAAB
AAQANwACAPsAAQAEAKsAAgD7AAEAAgCZAKMAAQAMAUABQQFCAUQBRgFHAUgBSQFKAUsBTQFQAAEABAFDAUwBTgFPAAEAAQCnAAEA
AQD7AAEAAQAzAAEABABUAFkAyADOAAEAAQCZAAIAAQDqAOwAAAABAAIA6gDsAAEACABUAFkAowDIAM4A6gDrAOwAAQACADMApwAA
AAEAAQABAAAAAQAAGscAAAAUAAAAAAAAGr8wghq7BgkqhkiG9w0BBwKgghqsMIIaqAIBATELMAkGBSsOAwIaBQAwYQYKKwYBBAGC
NwIBBKBTMFEwLAYKKwYBBAGCNwIBHKIegBwAPAA8ADwATwBiAHMAbwBsAGUAdABlAD4APgA+MCEwCQYFKw4DAhoFAAQU/D5rBnPm
XJqQL+7e12eYWsC1qI2gghWCMIIEwzCCA6ugAwIBAgITMwAAAG9lLVhtBxFGKAAAAAAAbzANBgkqhkiG9w0BAQUFADB3MQswCQYD
VQQGEwJVUzETMBEGA1UECBMKV2FzaGluZ3RvbjEQMA4GA1UEBxMHUmVkbW9uZDEeMBwGA1UEChMVTWljcm9zb2Z0IENvcnBvcmF0
aW9uMSEwHwYDVQQDExhNaWNyb3NvZnQgVGltZS1TdGFtcCBQQ0EwHhcNMTUwMzIwMTczMjAyWhcNMTYwNjIwMTczMjAyWjCBszEL
MAkGA1UEBhMCVVMxEzARBgNVBAgTCldhc2hpbmd0b24xEDAOBgNVBAcTB1JlZG1vbmQxHjAcBgNVBAoTFU1pY3Jvc29mdCBDb3Jw
b3JhdGlvbjENMAsGA1UECxMETU9QUjEnMCUGA1UECxMebkNpcGhlciBEU0UgRVNOOkMwRjQtMzA4Ni1ERUY4MSUwIwYDVQQDExxN
aWNyb3NvZnQgVGltZS1TdGFtcCBTZXJ2aWNlMIIBIjANBgkqhkiG9w0BAQEFAAOCAQ8AMIIBCgKCAQEAz+ZtzcEqza6oXtiVTy0D
Q0dzO7hC0tBXmt32UzZ31YhFJGrIq9Bm6YvFqg+e8oNGtirJ2DbG9KD/EW9m8F4UGbKxZ/jxXpSGqo4lr/g1E/2CL8c4XlPAdhzF
03k7sGPrT5OaBfCiF3HcxgyW0wAFLkxtWLN/tCwkcHuWaSxsingJbUmZjjo+ZpWPT394G2B7V8lR9EttUcM0t/g6CtYR38M6pR6g
ONzrrar4Q8SDmo2XNAM0BBrvrVQ2pNQaLP3DbvB45ynxuUTAcbQvxBCLDPc2Ynn9B1d96gV8TJ9OMD8nUDhmBrtdqD7FkNvfPHZW
rZUgNFNy7WlZbvBUH0DVOQIDAQABo4IBCTCCAQUwHQYDVR0OBBYEFPKmSSl4fFdwUmLP7ay3eyA0R9z9MB8GA1UdIwQYMBaAFCM0
+NlSRnAK7UD7dvuzK7DDNbMPMFQGA1UdHwRNMEswSaBHoEWGQ2h0dHA6Ly9jcmwubWljcm9zb2Z0LmNvbS9wa2kvY3JsL3Byb2R1
Y3RzL01pY3Jvc29mdFRpbWVTdGFtcFBDQS5jcmwwWAYIKwYBBQUHAQEETDBKMEgGCCsGAQUFBzAChjxodHRwOi8vd3d3Lm1pY3Jv
c29mdC5jb20vcGtpL2NlcnRzL01pY3Jvc29mdFRpbWVTdGFtcFBDQS5jcnQwEwYDVR0lBAwwCgYIKwYBBQUHAwgwDQYJKoZIhvcN
AQEFBQADggEBAI2zTLbY7A2Hhhle5ADnl7jVz0wKPL33VdP08KCvVXKcI5e5girHFgrFJxNZ0NowK4hCulID5l7JJWgnJ41kp235
t5pqqz6sQtAeJCbMVK/2kIFrHq1Dnxt7EFdqMjYxokRoAZhaKxK0iTH2TAyuFTy3JCRdu/98U0yExA3NRnd+KcqfskZigrQ0x/US
aVytec0x7ulHjvj8U/PkApBRa876neOFv1mAWRDVZ6NMpvLkoLTYwTqhakimiM5w9qmc3vNTkz1wcQD/vut8/P8IYw9LUVmrFRmQ
dB7/u72qNZs9nvMQFNV69h/W4nXzknQNrRbZEs+hm63SEuoAOyMVDM8wggTsMIID1KADAgECAhMzAAAAymzVMhI1xOFVAAEAAADK
MA0GCSqGSIb3DQEBBQUAMHkxCzAJBgNVBAYTAlVTMRMwEQYDVQQIEwpXYXNoaW5ndG9uMRAwDgYDVQQHEwdSZWRtb25kMR4wHAYD
VQQKExVNaWNyb3NvZnQgQ29ycG9yYXRpb24xIzAhBgNVBAMTGk1pY3Jvc29mdCBDb2RlIFNpZ25pbmcgUENBMB4XDTE0MDQyMjE3
MzkwMFoXDTE1MDcyMjE3MzkwMFowgYMxCzAJBgNVBAYTAlVTMRMwEQYDVQQIEwpXYXNoaW5ndG9uMRAwDgYDVQQHEwdSZWRtb25k
MR4wHAYDVQQKExVNaWNyb3NvZnQgQ29ycG9yYXRpb24xDTALBgNVBAsTBE1PUFIxHjAcBgNVBAMTFU1pY3Jvc29mdCBDb3Jwb3Jh
dGlvbjCCASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEBAJZxXe0GRvqEy51bt0bHsOG0ETkDrbEVc2Cc66e2bho8P/9l4zTx
pqUhXlaZbFjkkqEKXMLT3FIvDGWaIGFAUzGcbI8hfbr5/hNQUmCVOlu5WKV0YUGplOCtJk5MoZdwSSdefGfKTx5xhEa8HUu24g/F
xifJB+Z6CqUXABlMcEU4LYG0UKrFZ9H6ebzFzKFym/QlNJj4VN8SOTgSL6RrpZp+x2LR3M/tPTT4ud81MLrseTKp4amsVU1Mf0xW
wxMLdvEH+cxHrPuI1VKlHij6PS3Pz4SYhnFlEc+FyQlEhuFv57H8rEBEpamLIz+CSZ3VlllQE1kYc/9DDK0r1H8wQGcCAwEAAaOC
AWAwggFcMBMGA1UdJQQMMAoGCCsGAQUFBwMDMB0GA1UdDgQWBBQfXuJdUI1Whr5KPM8E6KeHtcu/gzBRBgNVHREESjBIpEYwRDEN
MAsGA1UECxMETU9QUjEzMDEGA1UEBRMqMzE1OTUrYjQyMThmMTMtNmZjYS00OTBmLTljNDctM2ZjNTU3ZGZjNDQwMB8GA1UdIwQY
MBaAFMsR6MrStBZYAck3LjMWFrlMmgofMFYGA1UdHwRPME0wS6BJoEeGRWh0dHA6Ly9jcmwubWljcm9zb2Z0LmNvbS9wa2kvY3Js
L3Byb2R1Y3RzL01pY0NvZFNpZ1BDQV8wOC0zMS0yMDEwLmNybDBaBggrBgEFBQcBAQROMEwwSgYIKwYBBQUHMAKGPmh0dHA6Ly93
d3cubWljcm9zb2Z0LmNvbS9wa2kvY2VydHMvTWljQ29kU2lnUENBXzA4LTMxLTIwMTAuY3J0MA0GCSqGSIb3DQEBBQUAA4IBAQB3
XOvXkT3NvXuD2YWpsEOdc3wXyQ/tNtvHtSwbXvtUBTqDcUCBCaK3cSZe1n22bDvJql9dAxgqHSd+B+nFZR+1zw23VMcoOFqI53vB
GbZWMrrizMuT269uD11E9dSw7xvVTsGvDu8gm/Lh/idd6MX/YfYZ0igKIp3fzXCCnhhy2CPMeixD7v/qwODmHaqelzMAUm8HuNOI
bN6kBjWnwlOGZRF3CY81WbnYhqgA/vgxfSz0jAWdwMHVd3Js6U1ZJoPxwrKIV5M1AHxQK7xZ/P4cKTiC095Sl0UpGE6WW526Xxuj
8SdQ6geV6G00DThX3DcoNZU6OJzU7WqFXQ4iEV57MIIFvDCCA6SgAwIBAgIKYTMmGgAAAAAAMTANBgkqhkiG9w0BAQUFADBfMRMw
EQYKCZImiZPyLGQBGRYDY29tMRkwFwYKCZImiZPyLGQBGRYJbWljcm9zb2Z0MS0wKwYDVQQDEyRNaWNyb3NvZnQgUm9vdCBDZXJ0
aWZpY2F0ZSBBdXRob3JpdHkwHhcNMTAwODMxMjIxOTMyWhcNMjAwODMxMjIyOTMyWjB5MQswCQYDVQQGEwJVUzETMBEGA1UECBMK
V2FzaGluZ3RvbjEQMA4GA1UEBxMHUmVkbW9uZDEeMBwGA1UEChMVTWljcm9zb2Z0IENvcnBvcmF0aW9uMSMwIQYDVQQDExpNaWNy
b3NvZnQgQ29kZSBTaWduaW5nIFBDQTCCASIwDQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEBALJyWVwZMGS/HZpgICBCmXZTbD4b
1m/My/Hqa/6XFhDg3zp0gxq3L6Ay7P/ewkJOI9VyANs1VwqJyq4gSfTwaKxNS42lvXlLcZtHB9r9Jd+ddYjPqnNEf9eB2/O98jak
yVxF3K+tPeAoaJcap6Vyc1bxF5Tk/TWUcqDWdl8ed0WDhTgW0HNbBbpnUo2lsmkv2hkL/pJ0KeJ2L1TdFDBZ+NKNYv3LyV9GMVC5
JxPkQDDPcikQKCLHN049oDI9kM2hOAaFXE5WgigqBTK3S9dPY+fSLWLxRT3nrAgA9kahntFbjCZT6HqqSvJGzzc8OJ60d1ylF56N
yxGPVjzBrAlfA9MCAwEAAaOCAV4wggFaMA8GA1UdEwEB/wQFMAMBAf8wHQYDVR0OBBYEFMsR6MrStBZYAck3LjMWFrlMmgofMAsG
A1UdDwQEAwIBhjASBgkrBgEEAYI3FQEEBQIDAQABMCMGCSsGAQQBgjcVAgQWBBT90TFO0yaKleGYYDuoMW+mPLzYLTAZBgkrBgEE
AYI3FAIEDB4KAFMAdQBiAEMAQTAfBgNVHSMEGDAWgBQOrIJgQFYnl+UlE/wq4QpTlVnkpDBQBgNVHR8ESTBHMEWgQ6BBhj9odHRw
Oi8vY3JsLm1pY3Jvc29mdC5jb20vcGtpL2NybC9wcm9kdWN0cy9taWNyb3NvZnRyb290Y2VydC5jcmwwVAYIKwYBBQUHAQEESDBG
MEQGCCsGAQUFBzAChjhodHRwOi8vd3d3Lm1pY3Jvc29mdC5jb20vcGtpL2NlcnRzL01pY3Jvc29mdFJvb3RDZXJ0LmNydDANBgkq
hkiG9w0BAQUFAAOCAgEAWTk+fyZGr+tvQLEytWrrDi9uqEn361917Uw7LddDrQv+y+ktMaMjzHxQmIAhXaw9L0y6oqhWnONwu7i0
+Hm1SXL3PupBf8rhDBdpy6WcIC36C1DEVs0t40rSvHDnqA2iA6VW4LiKS1fylUKc8fPv7uOGHzQ8uFaa8FMjhSqkghyT4pQHHfLi
TviMocroE6WRTsgb0o9ylSpxbZsa+BzwU9ZnzCL/XB3Nooy9J7J5Y1ZEolHN+emjWFbdmwJFRC9f9Nqu1IIybvyklRPk62nnqaIs
vsgrEA5ljpnb9aL6EiYJZTiU8XofSrvR4Vbo0HiWGFzJNRZf3ZMdSY4tvq00RBzuEBUaAF3dNVshzpjHCe6FDoxPbQ4TTj18KUic
ctHzbMrB7HCjV5JXfZSNoBtIA1r3z6NnCnSlNu0tLxfI5nI3EvRvsTxngvlSso0zFmUeDordEN5k9G/ORtTTF+l5xAS00/ss3x+K
nqwK+xMnQK3k+eGpf0a7B2BHZWBATrBC7E7ts3Z52Ao0CW0cgDEf4g5U3eWh++VHEK1kmP9QFi58vwUheuKVQSdpw5OPlcmN2Jsh
rg1cnPCiroZogwxqLbt2awAdlq3yFnv2FoMkuYjPaqhHMS+a3ONxPdcAfmJH0c6IybgY+g5yjcGjPa8CQGr/aZuW4hCoELQ3UAjW
wz0wggYHMIID76ADAgECAgphFmg0AAAAAAAcMA0GCSqGSIb3DQEBBQUAMF8xEzARBgoJkiaJk/IsZAEZFgNjb20xGTAXBgoJkiaJ
k/IsZAEZFgltaWNyb3NvZnQxLTArBgNVBAMTJE1pY3Jvc29mdCBSb290IENlcnRpZmljYXRlIEF1dGhvcml0eTAeFw0wNzA0MDMx
MjUzMDlaFw0yMTA0MDMxMzAzMDlaMHcxCzAJBgNVBAYTAlVTMRMwEQYDVQQIEwpXYXNoaW5ndG9uMRAwDgYDVQQHEwdSZWRtb25k
MR4wHAYDVQQKExVNaWNyb3NvZnQgQ29ycG9yYXRpb24xITAfBgNVBAMTGE1pY3Jvc29mdCBUaW1lLVN0YW1wIFBDQTCCASIwDQYJ
KoZIhvcNAQEBBQADggEPADCCAQoCggEBAJ+hbLHf20iSKnxrLhnhveLjxZlRI1Ctzt0YTiQP7tGn0UytdDAgEesH1VSVFUmUG0KS
rphcMCbaAGvoe73siQcP9w4EmPCJzB/LMySHnfL0Zxws/HvniB3q506jocEjU8qN+kXPCdBer9CwQgSi+aZsk2fXKNxGU7CG0OUo
Ri4nrIZPVVIM5AMs+2qQkDBuh/NZMJ36ftaXs+ghl3740hPzCLdTbVK0RZCfSABKR2YRJylmqJfk0waBSqL5hKcRRxQJgp+E7VV4
/gGaHVAIhQAQMEbtt94jRrvELVSfrx54QTF3zJvfO4OToWECtR0Nsfz3m7IBziJLVP/5BcPCIAsCAwEAAaOCAaswggGnMA8GA1Ud
EwEB/wQFMAMBAf8wHQYDVR0OBBYEFCM0+NlSRnAK7UD7dvuzK7DDNbMPMAsGA1UdDwQEAwIBhjAQBgkrBgEEAYI3FQEEAwIBADCB
mAYDVR0jBIGQMIGNgBQOrIJgQFYnl+UlE/wq4QpTlVnkpKFjpGEwXzETMBEGCgmSJomT8ixkARkWA2NvbTEZMBcGCgmSJomT8ixk
ARkWCW1pY3Jvc29mdDEtMCsGA1UEAxMkTWljcm9zb2Z0IFJvb3QgQ2VydGlmaWNhdGUgQXV0aG9yaXR5ghB5rRahSqClrUxzWPQH
Ey5lMFAGA1UdHwRJMEcwRaBDoEGGP2h0dHA6Ly9jcmwubWljcm9zb2Z0LmNvbS9wa2kvY3JsL3Byb2R1Y3RzL21pY3Jvc29mdHJv
b3RjZXJ0LmNybDBUBggrBgEFBQcBAQRIMEYwRAYIKwYBBQUHMAKGOGh0dHA6Ly93d3cubWljcm9zb2Z0LmNvbS9wa2kvY2VydHMv
TWljcm9zb2Z0Um9vdENlcnQuY3J0MBMGA1UdJQQMMAoGCCsGAQUFBwMIMA0GCSqGSIb3DQEBBQUAA4ICAQAQl4rDXANENt3ptK13
2855UU0BsS50cVttDBOrzr57j7gu1BKijG1iuFcCy04gE1CZ3XpA4le7r1iaHOEdAYasu3jyi9DsOwHu4r6PCgXIjUji8FMV3U+r
kuTnjWrVgMHmlPIGL4UD6ZEqJCJw+/b85HiZLg33B+JwvBhOnY5rCnKVuKE5nGctxVEO6mJcPxaYiyA/4gcaMvnMMUp2MT0rcgvI
6nA9/4UKE9/CCmGO8Ne4F+tOi3/FNSteo7/rvH0LQnvUU3Ih7jDKu3hlXFsBFwoUDtLaFJj1PLlmWLMtL+f5hYbMUVbonXCUbKw5
TNT2eb+qGHpiKe+imyk0BncaYsk9Hm0fgvALxyy7z0Oz5fnsfbXjpKh0NbhOxXEjEiZ2CzxSjHFaRkMUvLOzsE1nyJ9C/4B5IYCe
FTBm6EISXhrIniIh0EPpK+m79EjMLNTYMoBMJipIJF9a6lbvpt6Znco6b72BJ3QGEe52Ib+bgsEnVLaxaj2JoXZhtG6hE6a/qkfw
Em/9ijJssv7fUciMI8lmvZ0dhxJkAj0tr1mPuOQh5bWwymO0eFQF1EEuUKyUsKV4q7OglnUa2ZKHE3UiLzKoCG6gW4wlv6DvhMoh
1useT8ma7kng9wFlb4kLfchpyOZu6qeXzjEp/w7FW1zYTRuh2Povnj8uVRZryROj/TGCBKswggSnAgEBMIGQMHkxCzAJBgNVBAYT
AlVTMRMwEQYDVQQIEwpXYXNoaW5ndG9uMRAwDgYDVQQHEwdSZWRtb25kMR4wHAYDVQQKExVNaWNyb3NvZnQgQ29ycG9yYXRpb24x
IzAhBgNVBAMTGk1pY3Jvc29mdCBDb2RlIFNpZ25pbmcgUENBAhMzAAAAymzVMhI1xOFVAAEAAADKMAkGBSsOAwIaBQCggcQwGQYJ
KoZIhvcNAQkDMQwGCisGAQQBgjcCAQQwHAYKKwYBBAGCNwIBCzEOMAwGCisGAQQBgjcCARUwIwYJKoZIhvcNAQkEMRYEFOeBeUP1
9w/z1EKsIZ4lUNiLV1S1MGQGCisGAQQBgjcCAQwxVjBUoCqAKABNAGkAYwByAG8AcwBvAGYAdAAgAFQAeQBwAG8AZwByAGEAcABo
AHmhJoAkaHR0cDovL3d3dy5taWNyb3NvZnQuY29tL3R5cG9ncmFwaHkgMA0GCSqGSIb3DQEBAQUABIIBADtPHco6cqqDoLS4Ada0
82NcBorpMzH9ymuSSTjO5/4hKgo8J+iUl9JmvMKv3IPykeM/f/JWLM/ig9Ifk05qCp4c0bS/Rzc+blo+R4xeMiSpK2pK63PouBMy
0skkzoOzIm+kO7jwfmOsmIUnGdXBx1rGyAqwjVMiQXvfKi4AMRymgZRKJrPs2QLANb/HflbEn9uFpd+cHM9lcEsi0Pu8xCQOo6h+
y+oQQmSt050mmXXI+r1SRbWoVPsVBqUqC+1Q49DaebF0TsId5uvuHt7WGROYuiMtUZkafJHGwWN5JLe6wfE5FcABT5DAvGEhLKqC
xKmXMH2cmMg2+RuKY+4iuZahggIoMIICJAYJKoZIhvcNAQkGMYICFTCCAhECAQEwgY4wdzELMAkGA1UEBhMCVVMxEzARBgNVBAgT
Cldhc2hpbmd0b24xEDAOBgNVBAcTB1JlZG1vbmQxHjAcBgNVBAoTFU1pY3Jvc29mdCBDb3Jwb3JhdGlvbjEhMB8GA1UEAxMYTWlj
cm9zb2Z0IFRpbWUtU3RhbXAgUENBAhMzAAAAb2UtWG0HEUYoAAAAAABvMAkGBSsOAwIaBQCgXTAYBgkqhkiG9w0BCQMxCwYJKoZI
hvcNAQcBMBwGCSqGSIb3DQEJBTEPFw0xNTA0MTQyMTM2NDdaMCMGCSqGSIb3DQEJBDEWBBQbOQZbt6MLmm4j9p8PAunSyluWJTAN
BgkqhkiG9w0BAQUFAASCAQBhE1EtlW2MINCh3Vanrmqg9ZVk7iIj529Nh/XRleYviMO/xDeCzsb6xbbXwMpMAh3Ld5Dg5iYpRU50
al30X4ExgFLNMW7h9Iy8hc/vwgqzZs0UTMQcmhrPdfx0LlpRqlU6/D0GfOkzOp/sTUHd5ScVTrgKwwRL1IxOgwARuXIljI0lUgxY
FVNNpv6FXxSXgyoK4Xra6jeXRUGG2yuEEl1HJYoJirkfk2vTu++zfKM1V8Oaaf0Cr62oq4IBdWCdBwnO7M/YR87Xto52bJIy0WDL
+J2BTuI9hGgdL8H8UbDSHsJRBu32BnKTvvDvw9eQy43fQ4R9pUH2R3RXvhQFi9+vAA==
]==],
        ["selawksb.ttf"] = [==[
AAEAAAAPAIAAAwBwRFNJR6y+3LgAAJHEAAAa3EdERUYEAAO/AAB7WAAAAEpHUE9TydxDDAAAe6QAABFMR1NVQnN0itEAAIzwAAAE
1E9TLzJJFbuWAAABeAAAAGBjbWFwIvL3TAAAB1gAAAYGZ2FzcAABAAwAAHtMAAAADGdseWYtWQhIAAAQJAAAZGRoZWFkCATehAAA
APwAAAA2aGhlYQ5GA64AAAE0AAAAJGhtdHjGJVHqAAAB2AAABYBsb2NhrTKTwAAADWAAAALCbWF4cAFwAKYAAAFYAAAAIG5hbWXM
eHDyAAB0iAAABqNwb3N0/7gAMgAAeywAAAAgAAEAAAABAo9mh2fqXw889QABCAAAAAAA0US8UwAAAADRUtV8/L/9cQmZB7kAAAAH
AAIAAAAAAAAAAQAAB+v+UQAACe38v/oPCZkAAQAAAAAAAAAAAAAAAAAAAWAAAQAAAWAAWwAHAEoABAAAAAAAAAABAAAAAAAAAAMA
AQAEBIUCWAAFAAAFMwTMAAAAmQUzBMwAAALMADICSAgFAgsHAgQCBAICAwAAAAcAAAAAAAAAAAAAAABNUyAgAAAADSEiBdP+UQEN
CKICAiAAAJMAAAAABAAFmgAAACAAAwUqAAACNAAABXgADwV4AA8FeAAPBXgADwV4AA8FeAAPBXgADwV4AA8FeAAPBXgADwdIAAcE
8wCsBPsAUAT7AFAE+wBQBPsAUAT7AFAFzQCsBc0AOwXNAKwFzQA7BDAArAQwAKwEMACsBDAArAQwAKwEMACsBDAArAQwAKwEMACs
BBMArAWfAFEFnwBRBZ8AUQWfAFEF+wCrBfsACQJmAK8FugCvAmYAqgJm/7MCZv/CAmYAkAJm/8QCZv/YAmYAWgNUADgFAgCsBQIA
rAP7AKwD+wCpA/sArAP7AKwD+wCsA/sADAeAAK0GNQCsBjUArAY1AKwGNQCsBjUArAY1AKwGDgBQBg0AUAYNAFAGDQBQBg0AUAYO
AFAGDgBQBg4AUAYNAFAHfwBPBMUArQTFAK0GDgBQBRQArQUUAK0FFACtBRQArQRoAFAEaABQBGgAUARoAFAEaABQBIYAIgSGACIE
hgAiBIYAIgSGACIFsACaBbAAmgWwAJoFsACaBbAAmgWwAJoFsACaBbAAmgWwAJoFNwAMB9oAFAfaABQH2gAUB9oAFAfaABQFEQAN
BLYABgS2AAYEtgAGBLYABgS2AAYEwgAuBMIALgTCAC4EwgAuBDoARAQ6AEQEOgBEBDoARAQ6AEQEOgBEBDoARAQ6AEQEOgBEBDoA
RAajAEME4ACQA8sAUQPLAFEDywBRA8sAUQPLAFEE3wBRBKgAUAV9AFEE8QBRBEgAUARIAFAESABQBEgAUARIAFAESABQBEgAUARI
AFAESABQAuEAMQTfAE8E3wBPBN8ATwTfAE8EuACQBMwAHAIpAH4CKQCQAikAhAIp/8YCKf+jAikAcQIp/9gEiwB+Ain/fQIpAEwC
Kf9zAin/cwRPAJAETwCQAikAkAIpAIcC9wCQAikAQQMmAJACaAAbBy8AkAS8AJAEvACQBLwAkAS8AJAEvACQBLwAkATTAFAE0gBQ
BNIAUATRAFAE0gBQBNMAUATTAFAE0wANBNIAUAdnAE0E4ACQBOAAkATfAFEDDQCQAw0AkAMNAFoDDQBDA3oASQN6AEkDegBJA3oA
SQN6AEkEzQCQAvsAKgL7ACoD6AAqAvsAKgL7ACoEvAB+BLwAfgS8AH4EvAB+BLwAfgS8AH4EvAB+BLwAfgS8AH4EKwAIBi4AEwYu
ABMGLgATBi4AEwYuABMEKwAUBCkAAgQpAAIEKQACBCkAAgQpAAIDwwAoA8MAKAPDACgDwwAoBIEAXgSBALUEgQBzBIEAmASBACQE
gQCPBIEAbASBAIMEgQBhBIEAXQehAEMHfwA/B8MAgAMKAEEDIgBiAyIAgwOKAHADVv/xAgYAZwNWAJ8CBgBcAgYAIAbSAJACgQCt
AoEArgS8ACICBgB3A4gAfAOIAGkDrQC2Ai0AqwIGADsDZ//4A1IAEQLGAGQCxgBHAsYA0wLGAEACxgCbAsYAXggAAAAEAAAAAzkA
jwM5AI8EcwA1BHMAOwKuAEICrgAWA6MALQOjAF8DowBWAigAYAIoAHsCKAA0AMcAAASMAK4EcwBDBIEAYQSBAGsEgQBQBIEAfQSB
ADIFmADIBZgA7AWYAOwFmAEHBZgBBwWYAOwEzwCOBZgA7QbPAFcJ7QBXBZgA3wWYAN8CYQC+AmEAvgejAJMGqgB0A/AATAcJAI0H
CQCNA8kAWQYsAE8DCABxBZgA1AMrACYDKwAmAAD9/gAA/XAAAP0vAAD+lwAA/SoAAP5DAAD+lAAA/MEAAP5rAAD+DgAA/SMAAPy/
AAD+UAAA/gQAAAAJAAAAOwAA/TkAAP7GAl8APgKoABgDCQA4AbIAMwMJADMDkQBSAeMATgJkAJADCAArA1IAEQHqADoCMQA1AvEA
KgIYAFMAAAADAAAAAwAAAhQAAQAAAAAAHAADAAEAAAIUAAYB+AAAAAkA9wABAAAAAAAAAAEAAAAAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAAAQEAAQYBAgEiAS8BNgEHAQ8BEAD5ATEA/gETAQMBCQDpAOoA6wDsAO0A7gDvAPAA8QDyAP0BCAErASkB
KgEEATUAAgANAA4AEwAXACAAIQAlACcAMAAxADMAOQA6AEAASgBMAE0AUQBWAFsAZABlAGoAawBwAQ0A+gEOAT0BCgFZAHQAfwCA
AIUAiQCSAJMAlwCZAKMApQCnAK0ArgC0AL4AwADBAMUAywDQANkA2gDfAOAA5QELATMBDAEnAAAABgAKABEAGAA/AEMAXgB1AHkA
dwB4AH0AfACDAIoAjwCMAI0AmwCfAJwAnQCzALUAuAC2ALcAvADRANQA0gDTAT4BPAEgASUBOgD8ATcAygE5ATgBOwFSAVcAAAAM
AEcAAAEyAAAAAAEmAS0AAAAAAAAAAAAAAAAAAAAAAH4AuwEFAQEBLAAAASQAAAAAARUBFgD/AAAABwALAEgASQC9ARIBEQEaARsB
HAEdASgAAADjAG4AAAEjARcBGAAAAAABPwD7AR4BGQEwAAUAGgADABsAHQApACoAKwAtAEEAQgAAAEQAXABdAF8AmgFWAV4BWwFT
AVgBXQFVAVoBXAFUAAQD8gAAAFYAQAAFABYADQAvADkAfgCpALkBBwETARsBIwEnASsBMwE3AUgBTQFbAWcBawF+AZICGwI3AscC
3QMEAwgDDAMSAygDNh6FHvMgFCAaIB4gIiAmIDAgOiCsISL//wAAAA0AIAAwADoAoQCrALsBCgEWAR4BJgEqAS4BNgE5AUoBUAFe
AWoBbgGSAhgCNwLGAtgDAAMGAwoDEgMmAzUegB7yIBMgGCAcICAgJiAwIDkgrCEi//8BEgAAALkAAAAAAAAAAAAAAAAAAAAAAAAA
AAAAAAAAAAAAAAAAAAAA/5IAAP5tAAAAAAAAAAAAAP40AAAAAAAAAAAAAOEEAAAAAODZ4QDg3uB34BkAAQAAAFQAAABwAPgBCAEk
AbwBzgHYAeIB5AHmAfAB8gIQAhYCLAI+AkAAAAJeAAACYgJkAm4CdgJ6AAACfAKAAoICjAKOAAACjgKSAAAAAAAAAAAAAAAAAAEB
AAEGAQIBIgEvATYBBwEPARAA+QExAP4BEwEDAQkA/QEIASsBKQEqAQQBNQACAA0ADgATABcAIAAhACUAJwAwADEAMwA5ADoAQABK
AEwATQBRAFYAWwBkAGUAagBrAHABDQD6AQ4BPQEKAVkAdAB/AIAAhQCJAJIAkwCXAJkAowClAKcArQCuALQAvgDAAMEAxQDLANAA
2QDaAN8A4ADlAQsBMwEMAScBAQEgASUBIQEmATQBOgFXATgBFQEsARQBOQFbATwBMgD3APgBUgEtATcA+wFVAPYBFgD0APMA9QEF
AAcAAwAFAAsABgAKAAwAEQAdABgAGgAbAC0AKQAqACsAFAA/AEQAQQBCAEgAQwEuAEcAXwBcAF0AXgBsAEsAygB5AHUAdwB9AHgA
fAB+AIMAjwCKAIwAjQCfAJsAnACdAIYAswC4ALUAtgC8ALcBKAC7ANQA0QDSANMA4QC/AOMACAB6AAQAdgAJAHsADwCBABIAhAAQ
AIIAFQCHABYAiAAeAJAAHACOAB8AkQAZAIsAIgCUACQAlgAjAJUAJgCYAC4AoQAvAKIALACaACgAoAAyAKYANACoADYAqgA1AKkA
NwCrADgArAA7AK8APQCxADwAsAA+ALIARgC6AEUAuQBJAL0ATgDCAFAAxABPAMMAUgDGAFQAyABTAMcAWQDOAFgAzQBXAMwAYQDW
AGMA2ABgANUAYgDXAGcA3ABtAOIAbgBxAOYAcwDoAHIA5wBVAMkAWgDPAVYBVAFTAVgBXQFcAV4BWgFJAUABRAFQAUsBQQFIAUcB
TQFKAUIBRQFDAUwBTwFOAGkA3gBmANsAaADdAG8A5AESAREBGgEbARkBPgE/APwAAAAAAAAAAAAoAFgAlADIARABQAFwAa4B/AJE
AmwCpgLUAwwDRgOMA9AD+AQEBDgERARcBH4EogTGBP4FLAVMBWwFmgWwBegGNAZ6BsgG4gcMBxoHJgc8B1QHggekB7oHzgfyCAoI
LAhaCGoIggiOCKwIuAjUCQgJNAloCaAJ2goQClwKkgrQCxILaAumC+oMKAx2DMwNDg00DVwNng3KDgAOOg5yDrYPAg9QD6oP+hAO
ECoQSBByEJIQshDaEQYRRhFuEZwRxBH4Ej4SXBKYEtwTIhN+E8IT8hQSFDoUZhSmFM4U5hUGFSoVWBWeFaoVthXCFc4V2hXmFkIW
ThZaFsQW+hcmFzIXPhd+F4oXwhgKGBYYWhiSGJ4Yqhi2GMIYzhjaGOYZNBlcGZwZqBm0GcAZ5BoSGjYaRBpQGlwaaBp0GoAajBqY
Gqga1hruGw4bGhsoGzQbQBtMG1gbchuuG9Ib3hvqG/YcJhwyHGQccBx8HIgclBygHKwc6hz2HVQdjB3GHfgeFB4gHiweOB5wHnwe
iB7WHuIfOh9kH5QfoB/gH+wgGiAmIDIgPiBKIFYgYiCgIKwgyiEIIRQhICEsITghWiGAIYwhmCGkIbAhyCHUIeAh7CIgIjQiaCKi
IsAi9CMyI0YjoCPcJCQkWCSyJMYk+CUwJVIlYiV4JZQlxiXaJeomCCYSJkgmXiaeJqgmvCbKJvQnACcKJzYnQidUJ2AnfieKJ5gn
pie0J7wn3igAKBQoICgsKE4obiiCKIwolCiUKMYpCilSKZYpxin2KioqViqKKp4qtCrAKtArACsiK4AsBiweLD4sTCxgLOItPi1e
LbwuGi52LqAuzC7iLv4vKi86L1YvaC+IL5ovri/CL+gwBDASMCgwNjBSMH4wjDCaMMAwzjDeMPoxDDEqMTwxYjF+MYwxojGwMcwx
+DIeMjIAAAACAA8AAAVnBZoABwARAAABIQMhASEBIQMDJiYnIwYGBwMD5v2kXP7hAhMBOQIM/tyj0AQOBQQCEgTNARX+6wWa+mYB
5QJqEDkXD0gJ/ZYAAAMADwAABWcHJAADAAsAFQAAASE3IQMhAyEBIQEhAwMmJicjBgYHAwNC/vHjAUBw/aRc/uECEwE5Agz+3KPQ
BA4FBAISBM0GR9358f7rBZr6ZgHlAmoQORcPSAn9lgAAAAMADwAABWcHKwAMABQAHgAAACYnMxYzMjY3MwYGIwEhAyEBIQEhAwMm
JicjBgYHAwIZqAXBDoE+SAnCDaybAS39pFz+4QITATkCDP7co9AEDgUEAhIEzQYzfXtVKyp7ffri/usFmvpmAeUCahA5Fw9ICf2W
AAAAAAMADwAABWcHOwAGAA4AGAAAASMlMwUjJwEhAyEBIQEhAwMmJicjBgYHAwIk6AEa0QEi7KMBLP2kXP7hAhMBOQIM/tyj0AQO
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
/9kECgYCACIAdAAAAAMBSQLSAAD//wBE/9kECgVmACIAdAAAAAMBSwPGAAAAAgBE/mMECgPoADEAPQAABDcXBiMiJjU0NjcmJw4C
IyImJjU0NjYzMhc1NCYjIgYHJzY2MzIWFxMWFwYGFRQWMwA2NjUmIyIGFxQWMwPXGww1QGx0NzUsFxNcez9moV5lun1wb2BdMrlP
HI2gNtPbAQIBSUxPJSL+bWU3XGpVYgFYR/cMoRFZVDhtMV9cMlQyPoJhZZNPNUBcVRUR2hQTwL7+4JObN2MoJyoBqDFUNBw9Nis3
AAAA//8ARP/ZBAoGJQAiAHQAAAADAU0DNAAA//8ARP/ZBAoFuQAiAHQAAAADAVADkAAAAAMAQ//pBnMD6wAxADoARwAAABYWFRQH
BRYWMzI2NxcGBiMiJicOAiMiJiY1NDY2MzIXNzU0JiMiBgcnNjYzMhc2MxI1NCYjIgYHJQA2NyYnJiMiBhUUFjMFSslgGP1uGY9w
Q5ZLM0faWZjePxFslk5moV5lun1xbgFgXTO4TxyNoDbga4HZv2FnaHMOAa/8yIIfDAZgcFRiWEcD633KdlBTBVxnHh3PHihkZjZd
Nz6CYV+KSjYITVVOFBHnFBNqbf5jClBrdmUE/nU6MiQpID82LDgAAgCQ/+kEkAXsABEAIAAAABYWFRQGBiMiJwcjAyERNjYzEjY1
NCYjIgYHFRcUFhYzA1vKa23Ym9U9MNwCAQo0o2AzeX9zSHE4AUZ0RgPoet6To++CrJUF7P1xPE/81qWcf5EtMF91YYE+AAAAAQBR
/+kDnwPnABoAAAQmJjU0NjYXNhYXByYjIgYVFBYzMjY3FwYGIwGi3XR2459bsT0vbXWWh5GKO1tJQVi5Uxd65Z2b6X4BAR8a2ymK
iJCNFRjUHSAA//8AUf/pA58F8QAiAIAAAAADAUADkwAA//8AUf/pA58F8wAiAIAAAAADAUIDpAAAAAEAUf5BA58D5wArAAAEFhUU
ISInNRYzMjU0IyIHNS4CNTQ2Nhc2FhcHJiMiBhUUFjMyNjcXBgcVAs1g/tEsJSUjem4MG3yxXHbjn1uxPS9tdZaHkYo7W0lBm5Nc
U0zEA4EGREEDrxKD1Yub6X4BAR8a2ymKiJCNFRjUMglEAAD//wBR/+kDnwW4ACIAgAAAAAMBSAMTAAAAAgBR/9kErQXtABUAIwAA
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
65P2fj93/u26/sr+fbexAXQBKwEgAWaq/OplN1xqVGIBWEYBXP73fmlfMlQyPoJhZZNPNUBcVRUR2hQTwL7+4FRTK8Cd3AERgpL+
y/jx/tOONTuuRD63AYMBNgE4AYS4pv6i/uf+ezFUNAEbPTYsNgADAHT/1gaTBbMAIwAuADoAAAUkJwYEIyImJjU0NjY3JjU0NjMy
FhUUBgcWFzY2NxcGBgcWFwAXNjY1NCYjIgYVEjY3JicOAhUUFjMGS/7t6YT+4oqGw2ZhmW9+18W+zrSccppSijO4MItWw9f7v150
fVhOUFlJqVOxgVNrQXprKlyHY21dpWtikGMxu562yMKyjcVUcGdV03Rgd9pcblQDMYg4f1tVYGtf/IM9OXyIKUJOLUVPAAAAAQBM
AAADmgWaABEAAAEuAjU0NjYzIRUjESMRIxEjAZFkkk9IhlsCJWWaZqQDOQJMiFpeikmO+vQFDPr0AAAAAAMAjf/kBn0FtQAPAB8A
OQAABCQCNTQSJDMyBBIVFAIEIzYkEjU0AiQjIgQCFRQSBDMuAjU0NjYXNhYXByYjIgYVFDMyNjcXBgYjAq3+psbKAV7U1AFZx8r+
otKjAQeXlv76oqP++JWXAQeiea5cXbN+R4sxJVdbd2rfLkY8M0WSQRzBAVPSzwFXxcL+rNLP/qvFqZcBB6GjAQiXl/74oqP++Zar
YbR8e7dkAQEYFa0hbWzhEBSnFxoAAAAABACN/+QGfQW1AA8AHwAtADYAAAAEEhUUAgQjIiQCNTQSJDMSJBI1NAIkIyIEAhUUEgQz
AAYHEyMDIxEjESEyFhUFMzI2NTQmIwcEXQFZx8r+otLW/qbGygFe1J0BB5eW/vqio/74lZcBB6IBJFBEzNW7E7cBL3CD/pU5MzUv
LkQFtcL+rNLP/qvFwQFT0s8BV8X62JcBB6GjAQiXl/74oqP++ZYCnW0Z/r8BLf7TAvZ2bmUmKzYvAQAAAAACAFn/rgNFBdYALgA6
AAAAFxQGIyYnNxYXNjYnNCYmJy4CNTY3JiYnNDYzMhcHJiMGBgcUFhYXHgIVFAckFhYXNjU0JicGBgcDQQHMx6awQ6NwTlUBLkM+
W3RVAYE+RwG5sbyHOYB2QUICLUU7W3VVdP5yO09UYk1IU1cBAYCNoKUCTMVIAgFANCMuHhQeOndgw1Moc1SXnDzNOQE0OyMxIBYi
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
Nl87PGE3gi4iIi8uIyIuAAABACoEpALfBbkAFwAAACYnJiYjIhUjNDYzMhYXFhYzMjUzFAYjAflENScyE0yeaV8jQy8pNBlGnGpc
BKQaGxQUWoGRGxkWFVyAkgAAAQBTA6sBlwW4AAcAABM2NjczBgIHUyorBeoBRUAEEmzObJf+62EAAAAAHgFuAAEAAAAAAAAArwAA
AAEAAAAAAAEABwBKAAEAAAAAAAIACACvAAEAAAAAAAMAEAC3AAEAAAAAAAQAEAC3AAEAAAAAAAUADADHAAEAAAAAAAYAEADTAAEA
AAAAAAcAOwDjAAEAAAAAAAgAFQAHAAEAAAAAAAkACgEeAAEAAAAAAAsAIwEoAAEAAAAAAAwAIwEoAAEAAAAAAA0ATAFLAAEAAAAA
AA4AJgGXAAMAAQQJAAABXgG9AAMAAQQJAAEAIAMbAAMAAQQJAAIADgM7AAMAAQQJAAMAIAMbAAMAAQQJAAQAIAMbAAMAAQQJAAUA
GANJAAMAAQQJAAYAIANhAAMAAQQJAAcAdgOBAAMAAQQJAAgAKgHLAAMAAQQJAAkAFAP3AAMAAQQJAAsARgQLAAMAAQQJAAwARgQL
AAMAAQQJAA0AmARRAAMAAQQJAA4ATATpAAMAAQQJABAADgJRAAMAAQQJABEAEAMrqSAyMDE1IE1pY3Jvc29mdCBDb3Jwb3JhdGlv
biAod3d3Lm1pY3Jvc29mdC5jb20pLCB3aXRoIFJlc2VydmVkIEZvbnQgTmFtZSBTZWxhd2lrLiBTZWxhd2lrIGlzIGEgdHJhZGVt
YXJrIG9mIE1pY3Jvc29mdCBDb3Jwb3JhdGlvbiBpbiB0aGUgVW5pdGVkIFN0YXRlcyBhbmQvb3Igb3RoZXIgY291bnRyaWVzLlNl
bWlib2xkU2VsYXdpayBTZW1pYm9sZFZlcnNpb24gMS4wMVNlbGF3aWstU2VtaWJvbGRTZWxhd2lrIGlzIGEgdHJhZGVtYXJrIG9m
IHRoZSBNaWNyb3NvZnQgZ3JvdXAgb2YgY29tcGFuaWVzLkFhcm9uIEJlbGxodHRwOi8vd3d3Lm1pY3Jvc29mdC5jb20vdHlwb2dy
YXBoeVRoaXMgRm9udCBTb2Z0d2FyZSBpcyBsaWNlbnNlZCB1bmRlciB0aGUgU0lMIE9wZW4gRm9udCBMaWNlbnNlLCBWZXJzaW9u
IDEuMS5odHRwOi8vb3BlbnNvdXJjZS5vcmcvbGljZW5zZXMvT0ZMLTEuMQCpACAAMgAwADEANQAgAE0AaQBjAHIAbwBzAG8AZgB0
ACAAQwBvAHIAcABvAHIAYQB0AGkAbwBuACAAKAB3AHcAdwAuAG0AaQBjAHIAbwBzAG8AZgB0AC4AYwBvAG0AKQAsACAAdwBpAHQA
aAAgAFIAZQBzAGUAcgB2AGUAZAAgAEYAbwBuAHQAIABOAGEAbQBlACAAUwBlAGwAYQB3AGkAawAuACAAUwBlAGwAYQB3AGkAawAg
AGkAcwAgAGEAIAB0AHIAYQBkAGUAbQBhAHIAawAgAG8AZgAgAE0AaQBjAHIAbwBzAG8AZgB0ACAAQwBvAHIAcABvAHIAYQB0AGkA
bwBuACAAaQBuACAAdABoAGUAIABVAG4AaQB0AGUAZAAgAFMAdABhAHQAZQBzACAAYQBuAGQALwBvAHIAIABvAHQAaABlAHIAIABj
AG8AdQBuAHQAcgBpAGUAcwAuAFMAZQBsAGEAdwBpAGsAIABTAGUAbQBpAGIAbwBsAGQAUgBlAGcAdQBsAGEAcgBWAGUAcgBzAGkA
bwBuACAAMQAuADAAMQBTAGUAbABhAHcAaQBrAC0AUwBlAG0AaQBiAG8AbABkAFMAZQBsAGEAdwBpAGsAIABpAHMAIABhACAAdABy
AGEAZABlAG0AYQByAGsAIABvAGYAIAB0AGgAZQAgAE0AaQBjAHIAbwBzAG8AZgB0ACAAZwByAG8AdQBwACAAbwBmACAAYwBvAG0A
cABhAG4AaQBlAHMALgBBAGEAcgBvAG4AIABCAGUAbABsAGgAdAB0AHAAOgAvAC8AdwB3AHcALgBtAGkAYwByAG8AcwBvAGYAdAAu
AGMAbwBtAC8AdAB5AHAAbwBnAHIAYQBwAGgAeQBUAGgAaQBzACAARgBvAG4AdAAgAFMAbwBmAHQAdwBhAHIAZQAgAGkAcwAgAGwA
aQBjAGUAbgBzAGUAZAAgAHUAbgBkAGUAcgAgAHQAaABlACAAUwBJAEwAIABPAHAAZQBuACAARgBvAG4AdAAgAEwAaQBjAGUAbgBz
AGUALAAgAFYAZQByAHMAaQBvAG4AIAAxAC4AMQAuAGgAdAB0AHAAOgAvAC8AbwBwAGUAbgBzAG8AdQByAGMAZQAuAG8AcgBnAC8A
bABpAGMAZQBuAHMAZQBzAC8ATwBGAEwALQAxAC4AMQAAAwAAAAAAAP+1ADIAAAAAAAAAAAAAAAAAAAAAAAAAAAABAAIAAQAA//8A
CgABAAAADAAAAAAAIgACAAMAAgDoAAEBQAFNAAMBUAFRAAMAAQFAABEAAgACAAIAAQACAAEAAgACAAIAAgACAAIAAAACAAAAAAAC
AAAAAQAAAAoAtAG6AAJERkxUAA5sYXRuABwABAAAAAD//wACAAAACgA0AAhBWkUgAD5DQVQgAEhDUlQgAFJLQVogAFxNT0wgAGZS
T00gAHBUQVQgAHpUUksgAIQAAP//AAIAAQALAAD//wACAAIADAAA//8AAgADAA0AAP//AAIABAAOAAD//wACAAUADwAA//8AAgAG
ABAAAP//AAIABwARAAD//wACAAgAEgAA//8AAgAJABMAFG1hcmsAem1hcmsAgG1hcmsAhm1hcmsAjG1hcmsAkm1hcmsAmG1hcmsA
nm1hcmsApG1hcmsAqm1hcmsAsG1rbWsAtm1rbWsAvm1rbWsAxm1rbWsAzm1rbWsA1m1rbWsA3m1rbWsA5m1rbWsA7m1rbWsA9m1r
bWsA/gAAAAEAAAAAAAEAAAAAAAEAAAAAAAEAAAAAAAEAAAAAAAEAAAAAAAEAAAAAAAEAAAAAAAEAAAAAAAEAAAAAAAIAAQACAAAA
AgABAAIAAAACAAEAAgAAAAIAAQACAAAAAgABAAIAAAACAAEAAgAAAAIAAQACAAAAAgABAAIAAAACAAEAAgAAAAIAAQACAAMACAAQ
ABgABAAAAAEAGAAGAQAAAQ4EAAYCAAABDjAAAQ8IDxgABAAMAE4AEAACB3YAAgd8AAIHggABB2oAAgeIAAEHcAACB44AAgeUAAIH
mgACB6AAAgemAAIHrAAAB2QAAgeyAAIHuAADB74A5AeCB4gHjg2gB4IHiAeUDaAHggeIB5oNoAeCB4gHoA2gB4IHiAemDaAHggeI
B6wNoAeCB4gHsg2gB4IHiAeODaAHggeIB7gNoAeCB4gHvg2gB8QHygfQDaANoAfcB9YNoA2gB+gH4g2gDaAH6AfuDaANoAfoB/QN
oA2gB/oH4g2gDaAH6AgADaANoAgGCAwNoA2gCAYIDA2gDaAIBggSDaANoAgGCAwNoAgYCB4IJA2gCBgIHggqDaAIGAgeCDANoAgY
CB4INg2gCBgIHgg8DaAIGAgeCEINoAgYCB4ISA2gCBgIHghODaAIGAgeCCQNoA2gCFoIVA2gDaAIZghgDaANoAhmCGwNoA2gCHII
YA2gDaAIZgh4DaANoAh+CIQNoA2gCH4IhA2gCIoIkAiWDaAIigicCKINoAiKCJAIqA2gCIoIkAiuDaAIigiQCLQNoAiKCJAIug2g
CIoIkAjADaAIigiQCMYNoAiKCJAIlg2gDaAI0gjMDaANoAjeCNgNoA2gCOQI2A2gDaAI9gjqCPANoAj2CPwI8A2gCPYI6gjwDaAJ
AgjqCPANoAj2COoI8A2gCPYI6gjwDaAJDgkIDaANoAkaCRQNoA2gCRoJIA2gDaAJGgkmDaANoAksCRQNoA2gCRoJMg2gDaAJRAk4
CT4NoAlECUoJPg2gCUQJUAk+DaAJRAlWCT4NoAlECVwJPg2gCUQJOAk+DaAJRAliCT4NoAlECTgJPg2gCUQJaAk+CW4JdAl6DaAN
oAmGCYANoA2gCYYJgA2gDaAJkgmMCT4NoAmeCZgNoA2gCZ4JpA2gDaAJngmqDaANoAmwCZgNoA2gCbwJtg2gDaAJvAnCDaANoAm8
CcgNoA2gCc4Jtg2gDaAJ1Am2DaANoAnaCeANoA2gCdoJ4A2gDaAJ2gnmDaANoAnsCeANoA2gCfIJ4A2gCfgKCgn+CgQJ+AoKChAK
BAn4CgoKFgoECfgKCgocCgQJ+AoKCiIKBAn4CgoJ/goECfgKCgooCgQJ+AoKCf4KBAn4CgoKLgoEDaAKOgo0DaANoApGCkANoA2g
CkYKTA2gDaAKRgpSDaANoApGClgNoA2gCkYKXg2gDaAKagpkDaANoAp2CnANoA2gCnYKfA2gDaAKdgqCDaANoAp2CogNoA2gCnYK
jg2gDaAKmgqUDaANoAqaCqANoA2gCpoKpg2gDaAKmgqsDaAKsgq4Cr4NoAqyCrgKxA2gCrIKuArKDaAKsgq4CtANoAqyCrgK1g2g
CrIKuArcDaAKsgq4CuINoAqyCrgKvg2gCrIKuAroDaAKsgq4Cu4NoAr0CvoLAA2gDaALDAsGDaANoAsYCxINoA2gCxgLHg2gDaAL
GAskDaANoAsqCxINoA2gCxgLMA2gDaALDAsGCzYNoAsMCwYLNg2gCwwLBgs2CzwLQgtIDaALPAtCC04NoAs8C0ILVA2gCzwLQgta
DaALPAtCC2ANoAs8C0ILZg2gCzwLQgtsDaALPAtCC3INoAs8C0ILSA2gDaALfgt4DaANoAsMCwYNoA2gCwwLhA2gDaALDAuKDaAN
oAsMC5ANoA2gC5YLnA2gDaALoguoDaALrgu0C7oNoAuuC7QLug2gC64LtAvADaALrgu0C8YNoAuuC7QLzA2gC64LtAvSDaALrgu0
C9gNoAuuC94L5A2gC64LtAvqDaALrgu0C9INoA2gC7QLug2gDaALtAu6DaANoAsYC/ANoA2gC/YL8A2gDaALtAv8DAINoAu0DAgM
Ag2gC7QL/AwCDaAMDgv8DAINoAu0C/wMAg2gDBQMGgwgDaAMLAwmDaANoAw4DDINoA2gDDgMPg2gDaAMOAxEDaANoAxKDDINoA2g
DDgMMg2gDaAMOAxQDaANoAxiDFYMXA2gDGIMaAxcDaAMYgxuDFwNoAxiDHQMXA2gDGIMegxcDaAMYgxWDFwNoAxiDIAMXA2gDGIM
VgxcDaAMYgyGDFwMkgyMDJgMng2gCwwLBg2gDaALDAsGDaANoAsMCwYNoA2gDKoMpA2gDaAMqgx6DaANoAyqDLANoA2gDLYMpA2g
DaAMwgy8DaANoAzCDMgNoA2gDMIMzg2gDaAM1Ay8DaANoAzaDLwNoA2gDOwM4AzmDaAM7AzgDOYNoAzsDOAM5g2gDPIM4AzmDaAM
+AzgDOYM/gw4DDINBAz+DDgMPg0EDP4MOA0KDQQM/gw4DRANBAz+DDgNFg0EDP4MOAwyDQQM/gw4DRwNBAz+DDgMMg0EDP4MOA0i
DQQNoAgeDSgNoA2gDTQNLg2gDaANNA06DaANoA00DUANoA2gDTQNRg2gDaANNA1MDaANoA1YDVINoA2gDWQNXg2gDaANZA1qDaAN
oA1kDXANoA2gDWQNdg2gDaANZA18DaANoA2IDYINoA2gDYgNjg2gDaANiA2UDaANoA2IDZoNoAAB/0sACgAB/xIAAAAB/xYAAAAB
/o8DzgAB/q0DzgAB/n4DzgAB/nkDzgAB/xIDzgAB/jIDzgAB/w8DzgAB/0sDzgAB/i4DzgAB/lcDzgAB/ukDzgAB/o0DzgAB/0wD
zgABBOwACgABArwAAAABArwFaAABAugHiwABAr8HZwABAr4HjgABAr8HPwABAicHiwABAr4HhgABAr0G7gABAr4HZgABBpYACgAB
BSoAAAABBUwFXgABAnoFmgABAnoAAAABAs0FXgABAn0AAAABAvkHgQABAs8HgwABAq7+QQABAtAHMwABAucAAAABAsIFXgABAsQH
gwABA4AACgABAhUAAAABAjYFXgABAmEHgQABAjgHgwABAjgHhAABAjgHNQABAjgHMwABAaEHgQABAjgHfAABAgoFmgABAgoAAAAB
AxkFXgABAtAAAAABAxsHXQABApP9jAABAxsHMwABAv4AAAABAv4FXgABAWkACgABATQAAAABATQFXgABBBAAAAABBBAFmgABAV8H
gQABATUHhAABATYHNQABATYHMwABAJ4HgQABATYHfAABAaoFmgABAaoAAAABAoEFmgABAoEAAAABAkX9jAABATMFWwABA+cFmgAB
Af4AAAABAV4HfgABAcH9jAABA8AFmgABA8AAAAABAxsFXgABAxsAAAABA0YHgQABAxwHgwABAt79jAABAx0HXAABAwkFXgABBfsF
mgABAwkAAAABAzQHgQABAwoHhAABAwsHNQABAnMHgQABAwsHfAABAwsHXAABBscACgABBVsAAAABBX0FXgABAmMFmgABAmMAAAAB
AwcFmgABAwcAAAABAmkFVAABAooAAAABApQHdwABAmsHeQABAk79jAABAjcFXgABAjQAAAABAmMHgQABAjkHgwABAmX+QQABAff9
jAABAkUAAAABAkMFXgABAkUHgwABAnb+QQABAgj9jAABAxUACgABAtkFXgABBZwFmgABAtkAAAABAwQHgQABAtoHhAABAtsHNQAB
AkMHgQABAtsHfAABAtoG5AABApsFaAABApsAAAABA/4FXgABA+0AAAABBCkHgQABA/8HhAABBAAHNQABA2gHgQABAokFmgABAokA
AAABAlsFXgABAlsAAAABAocHgQABAl0HhAABAl4HNQABAcYHgQABAmEFXgABAmEAAAABAo0HgQABAmMHgwABAmQHMwABA84ACgAB
Ah0AAAABAh0DzgABAkgF8QABAh8FzQABAh8F9AABAh8FpQABAYcF8QABAh8F7AABAh8GQwABAh8FzAABAPEACgABA1cAAAABA1cD
zgABAnADzgABAnAAAAABAiIDzgABAigAAAABAk0F8QABAiMF8wABAln+QQABAiQFowABBMsDzgABA9oACgABAiQAAAABAjEDzgAB
Al0F8QABAjMF8wABAjMF9AABAjQFpQABAjQFowABAZsF8QABAjMF7AABAXEDzgABAXEAAAABAnIFzQABAqQGkAABAnIFowABAl0A
AAABAl0DzgABAnMAAAABAnMDzgABAUcACgABARUAAAABARUDzgABAUAF8QABARYF9AABARcFpQABARcFowABAH8F8QABA3cAAAAB
A3cDzgABARcF7AABAigDzgABAev9jAABARgFaAABAlgEAQABAUMHiwABANj9jAABATIAAAABATUFaAABAnUEAQABA5cDzgABA5cA
AAABAl8DzgABAl8AAAABAooF8QABAmAF8wABAiL9jAABAmEFzAABAmkDzgABBL8DzgABAmkAAAABApUF8QABAmsF9AABAmwFpQAB
AdMF8QABAmsF7AABAmsFzAABBVkAAAABBw8ACgABBWYDzgABBLwDzgABAagDzgABARcAAAABAaoF8wABANr9jAABAb4DzgABAaAA
AAABAekF8QABAb8F8wABAdD+QQABAWP9jAABAWoEaAABAqsDdwABAYEAAAABAbL+QQABAUT9jAABBEMACgABBKgDzgABAmAF9AAB
AmEFpQABAckF8QABAmEF7AABAmEGQwABAhUDzgABAxcDzgABAxcAAAABA0MF8QABAxkF9AABAxoFpQABAoEF8QABAhYDzgABAhYA
AAABAhQDzgABAhQAAAABAkAF8QABAhYF9AABAhcFpQABAX4F8QABAegDzgABAeIAAAABAhQF8QABAeoF8wABAesFowABAAAAAAAB
AUABQAABAAwAFgACAAAAEAAAABYAAgASABgAAf8SAAAAAf8WAAAAAf9D/kEAAf7a/YwAAQEUATAAAQAMAD4ADAAAAEoAAABQAAAA
VgAAAFwAAABiAAAAaAAAAG4AAAB0AAAAegAAAIAAAACGAAAAjAALAGAAZgBsAHIAeAB+AIQAigCQAJYAnAAB/o8DzgAB/q0DzgAB
/n4DzgAB/nkDzgAB/xIDzgAB/jIDzgAB/w8DzgAB/0sDzgAB/i4DzgAB/lcDzgAB/ukDzgAB/o0DzgAB/roF8QAB/q8FzQAB/oAF
8wAB/nsF9AAB/0YGkAAB/jQFpQAB/xEFowAB/rUF8QAB/lkF7AAB/usGQwAB/o8FzAACAAIBQAFNAAABUAFRAA4AAgAEAAIAPQAA
AD8AhQA8AIcAyQCDAMsA6ADGAAEAAgFDAUUAAQAMAUABQQFCAUQBRgFHAUgBSQFKAUsBTQFQAAEACwFAAUEBQgFEAUYBRwFIAUkB
SwFNAVAAAQAAAAoA2gLEAAJERkxUAA5sYXRuAB4ABAAAAAD//wADAAAACwAdADQACEFaRSAAQkNBVCAAUENSVCAAXktBWiAAbE1P
TCAAelJPTSAAiFRBVCAAllRSSyAApAAA//8ABAABAAoADAAeAAD//wAEAAIADQAVAB8AAP//AAQAAwAOABYAIAAA//8ABAAEAA8A
FwAhAAD//wAEAAUAEAAYACIAAP//AAQABgARABkAIwAA//8ABAAHABIAGgAkAAD//wAEAAgAEwAbACUAAP//AAQACQAUABwAJgAn
YWFsdADsYWFsdAD0YWFsdAD8YWFsdAEEYWFsdAEMYWFsdAEUYWFsdAEcYWFsdAEkYWFsdAEsYWFsdAE0Y2NtcAE8ZnJhYwFCZnJh
YwFIZnJhYwFOZnJhYwFUZnJhYwFaZnJhYwFgZnJhYwFmZnJhYwFsZnJhYwFyZnJhYwF4bG9jbAF+bG9jbAGEbG9jbAGKbG9jbAGQ
bG9jbAGWbG9jbAGcbG9jbAGibG9jbAGoc3VwcwGuc3VwcwG0c3VwcwG6c3VwcwHAc3VwcwHGc3VwcwHMc3VwcwHSc3VwcwHYc3Vw
cwHec3VwcwHkAAAAAgAAAAEAAAACAAAAAQAAAAIAAAABAAAAAgAAAAEAAAACAAAAAQAAAAIAAAABAAAAAgAAAAEAAAACAAAAAQAA
AAIAAAABAAAAAgAAAAEAAAABAAIAAAABAAwAAAABAAwAAAABAAwAAAABAAwAAAABAAwAAAABAAwAAAABAAwAAAABAAwAAAABAAwA
AAABAAwAAAABAAoAAAABAAMAAAABAAkAAAABAAYAAAABAAUAAAABAAQAAAABAAcAAAABAAgAAAABAAsAAAABAAsAAAABAAsAAAAB
AAsAAAABAAsAAAABAAsAAAABAAsAAAABAAsAAAABAAsAAAABAAsADwAgACgAMAA6AEQATABUAFwAZABsAHQAfACEAIwAlAABAAAA
AQEmAAMAAAABATQABgAAAAIAbAB+AAYAAAACAIgAnAABAAAAAQCmAAEAAAABAKQAAQAAAAEAogABAAAAAQCgAAEAAAABAJ4AAQAA
AAEAnAABAAAAAQCaAAEAAAABAJgABAAAAAEAlgABAAAAAQDeAAQAAAABANwAAwAAAAEA8gABAPoAAQAAAA0AAwAAAAEA4AACAQQA
6AABAAAADQADAAAAAgD8AQIAAQD8AAEAAAAOAAMAAAACAPQA7gABAPQAAQAAAA4AAQDmAAEAAQDgAAEAAQDmAAUAAQDgAAUAAQDa
AAUAAQDUAAUAAQDOAAUAAQDOAAwAAQDSAAIACgAgAAIABgAOAPMAAwEJAOsA9AADAQkA7QABAAQA9QADAQkA7QACAK4ACABVAFoA
pADJAM8A9gD3APgAAQCAAAEACAACAJoAngABACQAAQABAJgAAgAKABQAAQAEADcAAgD7AAEABACrAAIA+wABAAIAmQCjAAEADAFA
AUEBQgFEAUYBRwFIAUkBSgFLAU0BUAABAAQBQwFMAU4BTwABAAEApwABAAEA+wABAAEAMwABAAQAVABZAMgAzgABAAEAmQACAAEA
6gDsAAAAAQACAOoA7AABAAgAVABZAKMAyADOAOoA6wDsAAEAAgAzAKcAAAABAAEAAQAAAAEAABrHAAAAFAAAAAAAABq/MIIauwYJ
KoZIhvcNAQcCoIIarDCCGqgCAQExCzAJBgUrDgMCGgUAMGEGCisGAQQBgjcCAQSgUzBRMCwGCisGAQQBgjcCARyiHoAcADwAPAA8
AE8AYgBzAG8AbABlAHQAZQA+AD4APjAhMAkGBSsOAwIaBQAEFFZFkT9VcDbLDG8dPjbew737HN48oIIVgjCCBMMwggOroAMCAQIC
EzMAAABxsy6Ka4KqH04AAAAAAHEwDQYJKoZIhvcNAQEFBQAwdzELMAkGA1UEBhMCVVMxEzARBgNVBAgTCldhc2hpbmd0b24xEDAO
BgNVBAcTB1JlZG1vbmQxHjAcBgNVBAoTFU1pY3Jvc29mdCBDb3Jwb3JhdGlvbjEhMB8GA1UEAxMYTWljcm9zb2Z0IFRpbWUtU3Rh
bXAgUENBMB4XDTE1MDMyMDE3MzIwM1oXDTE2MDYyMDE3MzIwM1owgbMxCzAJBgNVBAYTAlVTMRMwEQYDVQQIEwpXYXNoaW5ndG9u
MRAwDgYDVQQHEwdSZWRtb25kMR4wHAYDVQQKExVNaWNyb3NvZnQgQ29ycG9yYXRpb24xDTALBgNVBAsTBE1PUFIxJzAlBgNVBAsT
Hm5DaXBoZXIgRFNFIEVTTjpCOEVDLTMwQTQtNzE0NDElMCMGA1UEAxMcTWljcm9zb2Z0IFRpbWUtU3RhbXAgU2VydmljZTCCASIw
DQYJKoZIhvcNAQEBBQADggEPADCCAQoCggEBAOqRvbKI/RRvITYoA2YzOmYI+1tLpKugKDRKQzIIwIblyT3VJbx7PmKH1n3vD3RT
o/GRY4h0f+gkzQNQxfHKABZ7pTmwBhw8RH7568SygbwXI7r9ZTgZhX/KoCn99jrACy9o9OA0Tn1vF8Bumar6f2El0SZw0nR932Fz
XM5UKjlRAzMJ+FCteMeJCLbUhSo/19gfUerv/GhetcHnB2gyjS9yUf4DMUdRxdLrcgevIJX42mr4d2fkYJpwTKtFy34Ir+WB1FfP
OswTdZ0mzaCiaVC8OoiU37BUON6JOc2GMqWQD36/7cyUJaZBhmEmx903flwN6BfKN3/oJLZOtPgbI+sCAwEAAaOCAQkwggEFMB0G
A1UdDgQWBBT4/SOHBZSAVs0zpUHCbMwINsiyojAfBgNVHSMEGDAWgBQjNPjZUkZwCu1A+3b7syuwwzWzDzBUBgNVHR8ETTBLMEmg
R6BFhkNodHRwOi8vY3JsLm1pY3Jvc29mdC5jb20vcGtpL2NybC9wcm9kdWN0cy9NaWNyb3NvZnRUaW1lU3RhbXBQQ0EuY3JsMFgG
CCsGAQUFBwEBBEwwSjBIBggrBgEFBQcwAoY8aHR0cDovL3d3dy5taWNyb3NvZnQuY29tL3BraS9jZXJ0cy9NaWNyb3NvZnRUaW1l
U3RhbXBQQ0EuY3J0MBMGA1UdJQQMMAoGCCsGAQUFBwMIMA0GCSqGSIb3DQEBBQUAA4IBAQAtBLTKKQtZ/C7qoK9MTmgE+JLtKcJm
zGtwyYfovof8XfTdT6Uab3iXrWsFOFFBcp055Bobw21x/HC208y2kFgEKD/WHu+DsxQYDJUL96URE5jGhVZe7jO0DDe1gOr1EmjZ
LnuGCHI7FHvU2dAWT8AvCx8tyuUb0K7phLCPC11zuBaBQCNYLOphqv69f9ONWnD8ec1mlmVjtQUSduIqOyvtgqya7CdBp5cOIxaf
QchObVMRQATMYJnamOwrrpf74H31uosA9CUXf2J6u1FXwfDwzZwbYXOtlYwrdiKoq3A4tAEofWZCU96f9Ad8WjAOggNZ9oSGuRUl
YrAL0s/x25ZFMIIE7DCCA9SgAwIBAgITMwAAAMps1TISNcThVQABAAAAyjANBgkqhkiG9w0BAQUFADB5MQswCQYDVQQGEwJVUzET
MBEGA1UECBMKV2FzaGluZ3RvbjEQMA4GA1UEBxMHUmVkbW9uZDEeMBwGA1UEChMVTWljcm9zb2Z0IENvcnBvcmF0aW9uMSMwIQYD
VQQDExpNaWNyb3NvZnQgQ29kZSBTaWduaW5nIFBDQTAeFw0xNDA0MjIxNzM5MDBaFw0xNTA3MjIxNzM5MDBaMIGDMQswCQYDVQQG
EwJVUzETMBEGA1UECBMKV2FzaGluZ3RvbjEQMA4GA1UEBxMHUmVkbW9uZDEeMBwGA1UEChMVTWljcm9zb2Z0IENvcnBvcmF0aW9u
MQ0wCwYDVQQLEwRNT1BSMR4wHAYDVQQDExVNaWNyb3NvZnQgQ29ycG9yYXRpb24wggEiMA0GCSqGSIb3DQEBAQUAA4IBDwAwggEK
AoIBAQCWcV3tBkb6hMudW7dGx7DhtBE5A62xFXNgnOuntm4aPD//ZeM08aalIV5WmWxY5JKhClzC09xSLwxlmiBhQFMxnGyPIX26
+f4TUFJglTpbuVildGFBqZTgrSZOTKGXcEknXnxnyk8ecYRGvB1LtuIPxcYnyQfmegqlFwAZTHBFOC2BtFCqxWfR+nm8xcyhcpv0
JTSY+FTfEjk4Ei+ka6Wafsdi0dzP7T00+LnfNTC67HkyqeGprFVNTH9MVsMTC3bxB/nMR6z7iNVSpR4o+j0tz8+EmIZxZRHPhckJ
RIbhb+ex/KxARKWpiyM/gkmd1ZZZUBNZGHP/QwytK9R/MEBnAgMBAAGjggFgMIIBXDATBgNVHSUEDDAKBggrBgEFBQcDAzAdBgNV
HQ4EFgQUH17iXVCNVoa+SjzPBOinh7XLv4MwUQYDVR0RBEowSKRGMEQxDTALBgNVBAsTBE1PUFIxMzAxBgNVBAUTKjMxNTk1K2I0
MjE4ZjEzLTZmY2EtNDkwZi05YzQ3LTNmYzU1N2RmYzQ0MDAfBgNVHSMEGDAWgBTLEejK0rQWWAHJNy4zFha5TJoKHzBWBgNVHR8E
TzBNMEugSaBHhkVodHRwOi8vY3JsLm1pY3Jvc29mdC5jb20vcGtpL2NybC9wcm9kdWN0cy9NaWNDb2RTaWdQQ0FfMDgtMzEtMjAx
MC5jcmwwWgYIKwYBBQUHAQEETjBMMEoGCCsGAQUFBzAChj5odHRwOi8vd3d3Lm1pY3Jvc29mdC5jb20vcGtpL2NlcnRzL01pY0Nv
ZFNpZ1BDQV8wOC0zMS0yMDEwLmNydDANBgkqhkiG9w0BAQUFAAOCAQEAd1zr15E9zb17g9mFqbBDnXN8F8kP7Tbbx7UsG177VAU6
g3FAgQmit3EmXtZ9tmw7yapfXQMYKh0nfgfpxWUftc8Nt1THKDhaiOd7wRm2VjK64szLk9uvbg9dRPXUsO8b1U7Brw7vIJvy4f4n
XejF/2H2GdIoCiKd381wgp4YctgjzHosQ+7/6sDg5h2qnpczAFJvB7jTiGzepAY1p8JThmURdwmPNVm52IaoAP74MX0s9IwFncDB
1XdybOlNWSaD8cKyiFeTNQB8UCu8Wfz+HCk4gtPeUpdFKRhOlludul8bo/EnUOoHlehtNA04V9w3KDWVOjic1O1qhV0OIhFeezCC
BbwwggOkoAMCAQICCmEzJhoAAAAAADEwDQYJKoZIhvcNAQEFBQAwXzETMBEGCgmSJomT8ixkARkWA2NvbTEZMBcGCgmSJomT8ixk
ARkWCW1pY3Jvc29mdDEtMCsGA1UEAxMkTWljcm9zb2Z0IFJvb3QgQ2VydGlmaWNhdGUgQXV0aG9yaXR5MB4XDTEwMDgzMTIyMTkz
MloXDTIwMDgzMTIyMjkzMloweTELMAkGA1UEBhMCVVMxEzARBgNVBAgTCldhc2hpbmd0b24xEDAOBgNVBAcTB1JlZG1vbmQxHjAc
BgNVBAoTFU1pY3Jvc29mdCBDb3Jwb3JhdGlvbjEjMCEGA1UEAxMaTWljcm9zb2Z0IENvZGUgU2lnbmluZyBQQ0EwggEiMA0GCSqG
SIb3DQEBAQUAA4IBDwAwggEKAoIBAQCycllcGTBkvx2aYCAgQpl2U2w+G9ZvzMvx6mv+lxYQ4N86dIMaty+gMuz/3sJCTiPVcgDb
NVcKicquIEn08GisTUuNpb15S3GbRwfa/SXfnXWIz6pzRH/XgdvzvfI2pMlcRdyvrT3gKGiXGqelcnNW8ReU5P01lHKg1nZfHndF
g4U4FtBzWwW6Z1KNpbJpL9oZC/6SdCnidi9U3RQwWfjSjWL9y8lfRjFQuScT5EAwz3IpECgixzdOPaAyPZDNoTgGhVxOVoIoKgUy
t0vXT2Pn0i1i8UU956wIAPZGoZ7RW4wmU+h6qkryRs83PDietHdcpReejcsRj1Y8wawJXwPTAgMBAAGjggFeMIIBWjAPBgNVHRMB
Af8EBTADAQH/MB0GA1UdDgQWBBTLEejK0rQWWAHJNy4zFha5TJoKHzALBgNVHQ8EBAMCAYYwEgYJKwYBBAGCNxUBBAUCAwEAATAj
BgkrBgEEAYI3FQIEFgQU/dExTtMmipXhmGA7qDFvpjy82C0wGQYJKwYBBAGCNxQCBAweCgBTAHUAYgBDAEEwHwYDVR0jBBgwFoAU
DqyCYEBWJ5flJRP8KuEKU5VZ5KQwUAYDVR0fBEkwRzBFoEOgQYY/aHR0cDovL2NybC5taWNyb3NvZnQuY29tL3BraS9jcmwvcHJv
ZHVjdHMvbWljcm9zb2Z0cm9vdGNlcnQuY3JsMFQGCCsGAQUFBwEBBEgwRjBEBggrBgEFBQcwAoY4aHR0cDovL3d3dy5taWNyb3Nv
ZnQuY29tL3BraS9jZXJ0cy9NaWNyb3NvZnRSb290Q2VydC5jcnQwDQYJKoZIhvcNAQEFBQADggIBAFk5Pn8mRq/rb0CxMrVq6w4v
bqhJ9+tfde1MOy3XQ60L/svpLTGjI8x8UJiAIV2sPS9MuqKoVpzjcLu4tPh5tUly9z7qQX/K4QwXaculnCAt+gtQxFbNLeNK0rxw
56gNogOlVuC4iktX8pVCnPHz7+7jhh80PLhWmvBTI4UqpIIck+KUBx3y4k74jKHK6BOlkU7IG9KPcpUqcW2bGvgc8FPWZ8wi/1wd
zaKMvSeyeWNWRKJRzfnpo1hW3ZsCRUQvX/TartSCMm78pJUT5Otp56miLL7IKxAOZY6Z2/Wi+hImCWU4lPF6H0q70eFW6NB4lhhc
yTUWX92THUmOLb6tNEQc7hAVGgBd3TVbIc6YxwnuhQ6MT20OE049fClInHLR82zKwexwo1eSV32UjaAbSANa98+jZwp0pTbtLS8X
yOZyNxL0b7E8Z4L5UrKNMxZlHg6K3RDeZPRvzkbU0xfpecQEtNP7LN8fip6sCvsTJ0Ct5PnhqX9GuwdgR2VgQE6wQuxO7bN2edgK
NAltHIAxH+IOVN3lofvlRxCtZJj/UBYufL8FIXrilUEnacOTj5XJjdibIa4NXJzwoq6GaIMMai27dmsAHZat8hZ79haDJLmIz2qo
RzEvmtzjcT3XAH5iR9HOiMm4GPoOco3Boz2vAkBq/2mbluIQqBC0N1AI1sM9MIIGBzCCA++gAwIBAgIKYRZoNAAAAAAAHDANBgkq
hkiG9w0BAQUFADBfMRMwEQYKCZImiZPyLGQBGRYDY29tMRkwFwYKCZImiZPyLGQBGRYJbWljcm9zb2Z0MS0wKwYDVQQDEyRNaWNy
b3NvZnQgUm9vdCBDZXJ0aWZpY2F0ZSBBdXRob3JpdHkwHhcNMDcwNDAzMTI1MzA5WhcNMjEwNDAzMTMwMzA5WjB3MQswCQYDVQQG
EwJVUzETMBEGA1UECBMKV2FzaGluZ3RvbjEQMA4GA1UEBxMHUmVkbW9uZDEeMBwGA1UEChMVTWljcm9zb2Z0IENvcnBvcmF0aW9u
MSEwHwYDVQQDExhNaWNyb3NvZnQgVGltZS1TdGFtcCBQQ0EwggEiMA0GCSqGSIb3DQEBAQUAA4IBDwAwggEKAoIBAQCfoWyx39tI
kip8ay4Z4b3i48WZUSNQrc7dGE4kD+7Rp9FMrXQwIBHrB9VUlRVJlBtCkq6YXDAm2gBr6Hu97IkHD/cOBJjwicwfyzMkh53y9Gcc
LPx754gd6udOo6HBI1PKjfpFzwnQXq/QsEIEovmmbJNn1yjcRlOwhtDlKEYuJ6yGT1VSDOQDLPtqkJAwbofzWTCd+n7Wl7PoIZd+
+NIT8wi3U21StEWQn0gASkdmEScpZqiX5NMGgUqi+YSnEUcUCYKfhO1VeP4Bmh1QCIUAEDBG7bfeI0a7xC1Un68eeEExd8yb3zuD
k6FhArUdDbH895uyAc4iS1T/+QXDwiALAgMBAAGjggGrMIIBpzAPBgNVHRMBAf8EBTADAQH/MB0GA1UdDgQWBBQjNPjZUkZwCu1A
+3b7syuwwzWzDzALBgNVHQ8EBAMCAYYwEAYJKwYBBAGCNxUBBAMCAQAwgZgGA1UdIwSBkDCBjYAUDqyCYEBWJ5flJRP8KuEKU5VZ
5KShY6RhMF8xEzARBgoJkiaJk/IsZAEZFgNjb20xGTAXBgoJkiaJk/IsZAEZFgltaWNyb3NvZnQxLTArBgNVBAMTJE1pY3Jvc29m
dCBSb290IENlcnRpZmljYXRlIEF1dGhvcml0eYIQea0WoUqgpa1Mc1j0BxMuZTBQBgNVHR8ESTBHMEWgQ6BBhj9odHRwOi8vY3Js
Lm1pY3Jvc29mdC5jb20vcGtpL2NybC9wcm9kdWN0cy9taWNyb3NvZnRyb290Y2VydC5jcmwwVAYIKwYBBQUHAQEESDBGMEQGCCsG
AQUFBzAChjhodHRwOi8vd3d3Lm1pY3Jvc29mdC5jb20vcGtpL2NlcnRzL01pY3Jvc29mdFJvb3RDZXJ0LmNydDATBgNVHSUEDDAK
BggrBgEFBQcDCDANBgkqhkiG9w0BAQUFAAOCAgEAEJeKw1wDRDbd6bStd9vOeVFNAbEudHFbbQwTq86+e4+4LtQSooxtYrhXAstO
IBNQmd16QOJXu69YmhzhHQGGrLt48ovQ7DsB7uK+jwoFyI1I4vBTFd1Pq5Lk541q1YDB5pTyBi+FA+mRKiQicPv2/OR4mS4N9wfi
cLwYTp2OawpylbihOZxnLcVRDupiXD8WmIsgP+IHGjL5zDFKdjE9K3ILyOpwPf+FChPfwgphjvDXuBfrTot/xTUrXqO/67x9C0J7
1FNyIe4wyrt4ZVxbARcKFA7S2hSY9Ty5ZlizLS/n+YWGzFFW6J1wlGysOUzU9nm/qhh6YinvopspNAZ3GmLJPR5tH4LwC8csu89D
s+X57H2146SodDW4TsVxIxImdgs8UoxxWkZDFLyzs7BNZ8ifQv+AeSGAnhUwZuhCEl4ayJ4iIdBD6Svpu/RIzCzU2DKATCYqSCRf
WupW76bemZ3KOm+9gSd0BhHudiG/m4LBJ1S2sWo9iaF2YbRuoROmv6pH8BJv/YoybLL+31HIjCPJZr2dHYcSZAI9La9Zj7jkIeW1
sMpjtHhUBdRBLlCslLCleKuzoJZ1GtmShxN1Ii8yqAhuoFuMJb+g74TKIdbrHk/Jmu5J4PcBZW+JC33Iacjmbuqnl84xKf8OxVtc
2E0bodj6L54/LlUWa8kTo/0xggSrMIIEpwIBATCBkDB5MQswCQYDVQQGEwJVUzETMBEGA1UECBMKV2FzaGluZ3RvbjEQMA4GA1UE
BxMHUmVkbW9uZDEeMBwGA1UEChMVTWljcm9zb2Z0IENvcnBvcmF0aW9uMSMwIQYDVQQDExpNaWNyb3NvZnQgQ29kZSBTaWduaW5n
IFBDQQITMwAAAMps1TISNcThVQABAAAAyjAJBgUrDgMCGgUAoIHEMBkGCSqGSIb3DQEJAzEMBgorBgEEAYI3AgEEMBwGCisGAQQB
gjcCAQsxDjAMBgorBgEEAYI3AgEVMCMGCSqGSIb3DQEJBDEWBBRh5civjxdPYhOQ8YE87hZ9JcCoQDBkBgorBgEEAYI3AgEMMVYw
VKAqgCgATQBpAGMAcgBvAHMAbwBmAHQAIABUAHkAcABvAGcAcgBhAHAAaAB5oSaAJGh0dHA6Ly93d3cubWljcm9zb2Z0LmNvbS90
eXBvZ3JhcGh5IDANBgkqhkiG9w0BAQEFAASCAQBiQdpv+w/We+LxaTehgl12UhOQbthVWaOj7mllSR5h03O/XXHvXmGYrt5OHGM4
kmAfRNaI0ufgirmDMMipXCzG8aTcUl1AQGtqHtfsQfPAviUG5KYBaSWW8lq5LhYE2SwgVYQm2sbonjNa1RPgqryKpvnu+bci712c
Gn5nqumMyxFF5CdhmGNFfZb6af1Is4teaREY146jKjeQ0ItNM4OPe/BtoBuYvFa1l7dvFdax9uTTluU8pqCjYnGq+z/mZOH+yFdc
wmS/Rw2YAB07tapv37NH59vUhnj+I/4fxdl2UXNqHxnYlvb71trGgVSQCW78BqSkFWTX/jORvH7/MQjaoYICKDCCAiQGCSqGSIb3
DQEJBjGCAhUwggIRAgEBMIGOMHcxCzAJBgNVBAYTAlVTMRMwEQYDVQQIEwpXYXNoaW5ndG9uMRAwDgYDVQQHEwdSZWRtb25kMR4w
HAYDVQQKExVNaWNyb3NvZnQgQ29ycG9yYXRpb24xITAfBgNVBAMTGE1pY3Jvc29mdCBUaW1lLVN0YW1wIFBDQQITMwAAAHGzLopr
gqofTgAAAAAAcTAJBgUrDgMCGgUAoF0wGAYJKoZIhvcNAQkDMQsGCSqGSIb3DQEHATAcBgkqhkiG9w0BCQUxDxcNMTUwNDE0MjEz
NjQ3WjAjBgkqhkiG9w0BCQQxFgQUJeIRMCIS3XzG2w9PxTtToOMne1cwDQYJKoZIhvcNAQEFBQAEggEAYQAYe5LXOE3oDiNOAA4x
0A++FDn7BOifXZX/ANvW+Z77MWL9jM1qMUEHR0PshZZLdm37y6zRQ9c3AiulawKa+lTvU5PrBwQImoL7QPGIV5O30LLzBjJSBbZT
i6d8sf9BxcXCpTAqt/I9kIqzZXsoIhR1KtQZUlZvgldljhcfil+JjGnkfHs7yJOjwAyTVvgyPBxh0wEmZn4b0OJuOa+vQq1M17AO
GIH/kjVpL7DSTYjXXhvfpw9VCgx0G6iREflk5wdaDKxGedIhydFmEkjXVHxYLbiyfvq7DUuJte/EovlKtFOn8k7D/V3Oz+CZSkIE
RnoP9qStzahJ39fAUS3kpAA=
]==],
    }
    local LEGACY_DIRS = { "ZackScript/fonts/", "fonts/" }
    local WRITE_DIR = "win11-cmd/fonts/"
    local cache = {}
    local b64Lookup = {}
    do
        local alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/"
        for i = 1, #alphabet do
            b64Lookup[string.byte(alphabet, i)] = i - 1
        end
    end

    local function decodeBase64(text)
        local parts, partCount = {}, 0
        local buf, bufCount = {}, 0
        local acc, bits = 0, 0
        for i = 1, #text do
            local v = b64Lookup[string.byte(text, i)]
            if v then
                acc = acc * 64 + v
                bits = bits + 6
                while bits >= 8 do
                    bits = bits - 8
                    local pw = 2 ^ bits
                    local b = math.floor(acc / pw)
                    acc = acc - b * pw
                    bufCount = bufCount + 1
                    buf[bufCount] = b
                    if bufCount == 4096 then
                        partCount = partCount + 1
                        parts[partCount] = string.char(table.unpack(buf, 1, bufCount))
                        bufCount = 0
                    end
                end
            end
        end
        if bufCount > 0 then
            partCount = partCount + 1
            parts[partCount] = string.char(table.unpack(buf, 1, bufCount))
        end
        return table.concat(parts)
    end

    return function(fileName)
        local cached = cache[fileName]
        if cached ~= nil then return cached end
        if type(getcustomasset) == "function" then
            for _, dir in ipairs(LEGACY_DIRS) do
                local ok, url = pcall(getcustomasset, dir .. fileName)
                if ok and type(url) == "string" then
                    cache[fileName] = url
                    return url
                end
            end
            local b64 = EMBEDDED_ASSETS[fileName]
            if b64 and type(writefile) == "function" then
                local rel = WRITE_DIR .. fileName
                local ok, url = pcall(function()
                    local data = decodeBase64(b64)
                    local same = false
                    if type(isfile) == "function" and type(readfile) == "function" then
                        local okFile, exists = pcall(isfile, rel)
                        if okFile and exists then
                            local okRead, current = pcall(readfile, rel)
                            same = okRead and current == data
                        end
                    end
                    if not same then
                        if type(makefolder) == "function" then
                            pcall(makefolder, WRITE_DIR)
                        end
                        writefile(rel, data)
                    end
                    return getcustomasset(rel)
                end)
                if ok and type(url) == "string" then
                    cache[fileName] = url
                    return url
                end
            end
        end
        cache[fileName] = ""
        return ""
    end
end)()

--==========================================================================
-- 字型（外部自訂字型，找不到時退回內建字型）
--==========================================================================
local function loadFont(fileName, fallbackEnum, weight)
    local asset = getAssetUrl(fileName)
    if asset ~= "" then
        local ok2, f = pcall(function()
            return Font.new(asset, weight or Enum.FontWeight.Regular, Enum.FontStyle.Normal)
        end)
        if ok2 and f then return f end
    end
    local ok3, f3 = pcall(function()
        return Font.fromEnum(fallbackEnum)
    end)
    if ok3 then return f3 end
    return Font.new("rbxasset://fonts/families/RobotoMono.json", Enum.FontWeight.Regular, Enum.FontStyle.Normal)
end

local FONT_MONO, FONT_UI, FONT_UI_SB
do
    FONT_MONO = loadFont("CascadiaMono.ttf", Enum.Font.Code, Enum.FontWeight.Regular)
    FONT_UI = loadFont("selawk.ttf", Enum.Font.Gotham, Enum.FontWeight.Regular)
    FONT_UI_SB = loadFont("selawksb.ttf", Enum.Font.GothamBold, Enum.FontWeight.SemiBold)
end

-- 終端文字點陣圖集（Cascadia Mono + Microsoft JhengHei UI，預先由工具點陣化，
-- 避免 Roblox 自訂字型在逐格排版時漏繪小寫 i 等字形）
local ATLAS = { narrow = nil, wide = nil }
do
    local a = getAssetUrl("atlas_narrow.png")
    local b = getAssetUrl("atlas_wide.png")
    if a ~= "" then ATLAS.narrow = a end
    if b ~= "" then ATLAS.wide = b end
end

--==========================================================================
-- 通用小工具
--==========================================================================
local function new(className, props, children)
    local inst = Instance.new(className)
    local parent = nil
    if props then
        for k, v in pairs(props) do
            if k == "Parent" then parent = v else inst[k] = v end
        end
    end
    if children then
        for _, c in ipairs(children) do
            if c then c.Parent = inst end
        end
    end
    if parent then inst.Parent = parent end
    return inst
end

local function frame(props, children)
    local base = {
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
    }
    if props then
        for k, v in pairs(props) do base[k] = v end
    end
    return new("Frame", base, children)
end

local function button(props, children)
    local base = {
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        AutoButtonColor = false,
        Text = "",
        TextTransparency = 1,
        TextSize = 1,
    }
    if props then
        for k, v in pairs(props) do base[k] = v end
    end
    return new("TextButton", base, children)
end

local function label(props, children)
    local base = {
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Text = "",
        RichText = false,
        TextXAlignment = Enum.TextXAlignment.Left,
        TextYAlignment = Enum.TextYAlignment.Top,
        TextColor3 = C.fg,
        FontFace = FONT_MONO,
        TextSize = TEXT_SIZE,
        ClipsDescendants = false,
    }
    if props then
        for k, v in pairs(props) do base[k] = v end
    end
    return new("TextLabel", base, children)
end

-- 像素圖示：map 為字元→顏色表，rows 為等長字串陣列；每格 1×1 px
local function pixelArt(parent, ox, oy, rows, colors, zIndex)
    for y = 1, #rows do
        local row = rows[y]
        for x = 1, #row do
            local ch = row:sub(x, x)
            local col = colors[ch]
            if col then
                frame({
                    Parent = parent,
                    Position = UDim2.fromOffset(ox + x - 1, oy + y - 1),
                    Size = UDim2.fromOffset(1, 1),
                    BackgroundColor3 = col,
                    BackgroundTransparency = 0,
                    ZIndex = zIndex or 5,
                })
            end
        end
    end
end

-- 交叉線（關閉按鈕）以旋轉 1px 線段製作，可反鋸齒成平滑 X
local function makeX(parent, cx, cy, size, thickness, color, zIndex)
    local len = size * 1.4142
    local a = frame({
        Parent = parent,
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromOffset(cx, cy),
        Size = UDim2.fromOffset(len, thickness),
        BackgroundColor3 = color,
        BackgroundTransparency = 0,
        Rotation = 45,
        ZIndex = zIndex or 6,
    })
    local b = frame({
        Parent = parent,
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromOffset(cx, cy),
        Size = UDim2.fromOffset(len, thickness),
        BackgroundColor3 = color,
        BackgroundTransparency = 0,
        Rotation = -45,
        ZIndex = zIndex or 6,
    })
    return a, b
end

-- 分頁關閉鈕的 X：9×9 像素圖，亮度值量自 Windows Terminal 1.25 實窗
-- （#0C0C0C 背景上以白色抗鋸齒後的 R 值）。改用「白色 + 對應透明度」的
-- 1×1 方塊重建；旋轉線段在 Roblox 小於 1px 時會塌成 0 高度而不顯示。
local TAB_X_PIXELS = {
    { 117, 95, 0, 0, 0, 0, 0, 42, 152 },
    { 95, 237, 95, 0, 0, 0, 42, 228, 152 },
    { 0, 95, 237, 95, 0, 42, 228, 152, 0 },
    { 0, 0, 95, 237, 117, 228, 152, 0, 0 },
    { 0, 0, 0, 117, 255, 181, 0, 0, 0 },
    { 0, 0, 42, 228, 181, 237, 95, 0, 0 },
    { 0, 42, 228, 152, 0, 95, 237, 95, 0 },
    { 42, 228, 152, 0, 0, 0, 95, 237, 95 },
    { 152, 152, 0, 0, 0, 0, 0, 95, 191 },
}

local function makeTabX(parent, ox, oy, color, zIndex)
    local cells = {}
    for r = 1, #TAB_X_PIXELS do
        local row = TAB_X_PIXELS[r]
        for c = 1, #row do
            local v = row[c]
            if v > 0 then
                -- 237/181 經引擎量化會多 1 階（238/182），補 -0.25 使其精確；其餘值不動
                local bias = (v == 237 or v == 181) and -0.25 or 0
                local alpha = (v - 12 + bias) / 243
                cells[#cells + 1] = frame({
                    Parent = parent,
                    Position = UDim2.fromOffset(ox + c - 1, oy + r - 1),
                    Size = UDim2.fromOffset(1, 1),
                    BackgroundColor3 = color,
                    BackgroundTransparency = 1 - alpha,
                    ZIndex = zIndex or 6,
                })
            end
        end
    end
    return {
        setColor = function(c)
            for _, cell in ipairs(cells) do
                cell.BackgroundColor3 = c
            end
        end,
    }
end

local function setXColor(xa, xb, color)
    if type(xa) == "table" and xa.setColor then
        xa.setColor(color)
        return
    end
    xa.BackgroundColor3 = color
    xb.BackgroundColor3 = color
end

local function round(num)
    return math.floor(num + 0.5)
end

-- UTF-8：字串轉字元陣列
local function toChars(str)
    local out = {}
    if utf8.len(str) then
        for _, code in utf8.codes(str) do
            out[#out + 1] = { ch = utf8.char(code), code = code }
        end
    else
        for i = 1, #str do
            out[#out + 1] = { ch = str:sub(i, i), code = str:byte(i) }
        end
    end
    return out
end

local function charLen(code)
    if code < 0x80 then return 1
    elseif code < 0x800 then return 2
    elseif code < 0x10000 then return 3
    else return 4 end
end

-- 全形（佔 2 格）字元判斷
local function isWide(code)
    if code < 0x1100 then return false end
    if code <= 0x115F then return true end
    if code >= 0x2E80 and code <= 0xA4CF and code ~= 0x303F then return true end
    if code >= 0xAC00 and code <= 0xD7A3 then return true end
    if code >= 0xF900 and code <= 0xFAFF then return true end
    if code >= 0xFE30 and code <= 0xFE4F then return true end
    if code >= 0xFF00 and code <= 0xFF60 then return true end
    if code >= 0xFFE0 and code <= 0xFFE6 then return true end
    if code >= 0x20000 and code <= 0x3FFFD then return true end
    return false
end

local function formatNumber(n)
    local s = tostring(math.floor(tonumber(n) or 0))
    local out = s
    while true do
        local replaced
        out, replaced = out:gsub("^(-?%d+)(%d%d%d)", "%1,%2")
        if replaced == 0 then break end
    end
    return out
end

local function trim(s)
    return (s:gsub("^%s+", ""):gsub("%s+$", ""))
end

local function utf8CharCount(text)
    return utf8.len(text) or 0
end

local function splitLines(text)
    local out = {}
    text = text:gsub("\r\n", "\n"):gsub("\r", "\n")
    if text == "" then return out end
    local start = 1
    while true do
        local idx = text:find("\n", start, true)
        if not idx then
            if start <= #text then
                out[#out + 1] = text:sub(start)
            end
            break
        end
        out[#out + 1] = text:sub(start, idx - 1)
        start = idx + 1
    end
    return out
end

--==========================================================================
-- 真實 cmd.exe 輸出內容（zh-TW，擷取自本機 Windows 11 cmd.exe）
--==========================================================================
local HELP_TEXT = [==[要了解特定命令的詳細資訊，請輸入 HELP 命令名稱
ASSOC          顯示或修改檔案副檔名關聯。
ATTRIB         顯示或變更檔案屬性。
BREAK          設定或清除擴充的 CTRL+C 檢查。
BCDEDIT        設定 boot 資料庫檔案的內容來控制開機載入。
CACLS          顯示或修改檔案的存取控制清單 (ACLs)。
CALL           從一個批次程式呼叫另一個批次程式。
CD             顯示或變更目前目錄的名稱。
CHCP           顯示或設定作用中的字碼頁編號。
CHDIR          顯示或變更目前目錄的名稱。
CHKDSK         檢查磁碟並顯示狀態報告。
CHKNTFS        顯示或修改開機時的磁碟檢查。
CLS            清除螢幕。
CMD            開始新的 Windows 命令直譯器。
COLOR          設定預設主控台的前景和背景色彩。
COMP           比較兩個或兩組檔案的內容。
COMPACT        顯示或變更 NTFS 磁碟分割上的檔案壓縮。
CONVERT        將 FAT 磁碟區轉換成 NTFS 格式。您不可
               轉換目前的磁碟機。
COPY           將一個或數個檔案複製到另一個位置。
DATE           顯示或設定日期。
DEL            刪除檔案。
DIR            顯示目錄中的檔案和子目錄清單。
DISKPART       顯示或設定磁碟分割內容。
DOSKEY         編輯命令列、重新呼叫 Windows 命令和建立巨集。
DRIVERQUERY    顯示目前裝置驅動程式狀態和內容。
ECHO           顯示訊息、開啟或關閉命令回音。
ENDLOCAL       結束批次檔環境變更的當地語系化工作。
ERASE          刪除一或多個檔案。
EXIT           結束 CMD.EXE 程式 (命令直譯器)。
FC             比較兩個或兩組檔案，然後顯示兩者之間的相異處。
FIND           搜尋一或多個檔案中的文字字串。
FINDSTR        在檔案中搜尋字串。
FOR            在一組檔案中的每個檔案執行一個特定的命令。
FORMAT         將磁碟格式化供 Windows 使用。
FSUTIL         顯示或設定檔案系統內容。
FTYPE          顯示或修改用於檔案副檔名關聯中的檔案類型。
GOTO           將 Windows 命令直譯器指向批次程式中已經加了標籤的列。
GPRESULT       顯示電腦或使用者的群組原則資訊。
HELP           為 Windows 命令提供說明資訊。
ICACLS         顯示、修改、備份或還原檔案與目錄的 ACL。
IF             在批次程式中執行有條件的處理。
LABEL          建立、變更或刪除磁碟的磁碟區標籤。
MD             建立目錄。
MKDIR          建立目錄。
MKLINK         建立符號連結與永久連結
MODE           設定系統裝置。
MORE           以一次一頁螢幕的方式來顯示輸出。
MOVE           將一或多個檔案從某個目錄移動到另一個目錄。
OPENFILES      顯示遠端使用者因檔案共用而開啟的檔案。
PATH           顯示或設定可執行檔的搜尋路徑。
PAUSE          暫停處理批次檔並顯示訊息。
POPD           還原 PUSHD 儲存之目前目錄先前的值。
PRINT          列印文字檔案。
PROMPT         變更 Windows 命令提示字元。
PUSHD          儲存目前的目錄，然後變更它。
RD             移除目錄。
RECOVER        從損壞或不良的磁碟中復原可讀取的資訊。
REM            在批次檔或 CONFIG.SYS 中記錄註解 (備註)。
REN            重新命名一或多個檔案。
RENAME         重新命名一或多個檔案。
REPLACE        取代檔案。
RMDIR          移除目錄。
ROBOCOPY       用於複製檔案與目錄樹狀結構的進階公用程式
SET            顯示、設定或移除 Windows 環境變數。
SETLOCAL       開始執行批次檔中環境變更的當地語系化工作。
SC             顯示或設定服務 (背景處理程序)。
SCHTASKS       排定電腦上要執行的命令與程式。
SHIFT          變更批次檔中可取代參數的位置。
SHUTDOWN       允許從本機或遠端將電腦關機。
SORT           將輸入排序。
START          開始另一個視窗來執行指定的程式或命令。
SUBST          將路徑與磁碟機代號相關聯。
TASKLIST       顯示所有目前正在執行的工作，包括服務。
TASKKILL       刪除或停止正在執行的處理程序或應用程式。
TIME           顯示或設定系統時間。
TITLE          設定 CMD.EXE 工作階段的視窗標題。
TREE           以圖形方式顯示磁碟機或路徑的目錄結構。
TYPE           顯示文字檔的內容。
VER            顯示 Windows 版本。
VERIFY         告訴 Windows 是否要檢查您的檔案是否已正確寫入到磁碟。
VOL            顯示磁碟區標籤與序號。
XCOPY          複製檔案與目錄樹狀結構。
WMIC           顯示互動式命令殼層中的 WMI 資訊。

如需有關工具的詳細資訊，請參閱線上說明中的命令列參照。
]==]

local COLOR_HELP_TEXT = [==[設定預設主控台的前景與背景色彩。

COLOR [attr]

  attr        指定主控台輸出的色彩屬性

色彩屬性由兩個十六進位數字所指定 -- 
第一個對應到背景，第二個對應到前景。
每一個位數可為以下其中一個值:

    0 = 黑色        8 = 灰色
    1 = 藍色        9 = 淡藍色
    2 = 綠色        A = 淡綠色
    3 = 藍綠色      B = 淡藍綠色
    4 = 紅色        C = 淡紅色
    5 = 紫色        D = 淡紫色
    6 = 黃色        E = 淡黃色
    7 = 白色        F = 亮白色

若未指定引數，此命令會還原成 CMD.EXE 啟動時的色彩。
此值可能來自目前
主控台視窗、/T 命令列切換參數或
來自 DefaultColor 登錄值。

若嘗試執行 COLOR 命令
並將前景與背景色彩設定為相同色彩，則 COLOR 命令
會將 ERRORLEVEL 設定為 1。

範例: "COLOR fc" 會在亮白色背景上產生淡紅色
]==]

local TASKLIST_LINES = {
    "映像名稱                       PID 工作階段名稱      工作階段 #    RAM使用量",
    "========================= ======== ================ =========== ============",
    "System Idle Process              0 Services                   0          8 K",
    "System                           4 Services                   0      6,740 K",
    "Registry                       224 Services                   0     38,428 K",
    "smss.exe                       824 Services                   0      1,176 K",
    "csrss.exe                     1084 Services                   0      6,912 K",
    "wininit.exe                   1176 Services                   0      9,264 K",
    "csrss.exe                     1184 Console                    1      7,348 K",
    "services.exe                  1260 Services                   0     17,836 K",
    "winlogon.exe                  1288 Console                    1     13,956 K",
    "lsass.exe                     1320 Services                   0     26,708 K",
    "svchost.exe                   1488 Services                   0     36,468 K",
    "fontdrvhost.exe               1520 Services                   0      5,416 K",
    "fontdrvhost.exe               1524 Console                    1     12,180 K",
    "WUDFHost.exe                  1596 Services                   0     16,580 K",
    "svchost.exe                   1652 Services                   0     18,208 K",
    "dwm.exe                       1956 Console                    1     77,576 K",
    "MsMpEng.exe                   4904 Services                   0    229,872 K",
    "conhost.exe                   5984 Services                   0      9,888 K",
    "conhost.exe                   5992 Services                   0      9,900 K",
    "sihost.exe                    9936 Console                    1     48,180 K",
    "taskhostw.exe                 5300 Console                    1     21,384 K",
    "explorer.exe                 10256 Console                    1    198,168 K",
    "RuntimeBroker.exe            12988 Console                    1     13,844 K",
    "TextInputHost.exe            14048 Console                    1    125,840 K",
    "Madium.exe                    2060 Console                    1     68,848 K",
    "Discord.exe                   8048 Console                    1    161,240 K",
    "Discord.exe                  11600 Console                    1    119,884 K",
    "RobloxPlayerBeta.exe          4616 Console                    1    413,580 K",
    "msedge.exe                    9792 Console                    1    171,280 K",
    "msedge.exe                    3688 Console                    1     15,448 K",
    "RuntimeBroker.exe              424 Console                    1     14,616 K",
    "taskhostw.exe                11780 Console                    1     20,428 K",
    "WindowsTerminal.exe 11360 Console 1 96,420",
    "WindowsTerminal.exe          11360 Console                    1     96,420 K",
    "cmd.exe                      15228 Console                    1      4,872 K",
}

--==========================================================================
-- 遊戲瀏覽器虛擬檔案系統（啟動時快照 game，Dex Explorer 風格）
--==========================================================================
local getNode, resolvePath, resolveNode, stripQuotes, fsapi
do
local MAX_NODES = 20000
local MAX_DEPTH = 32
local MAX_NAME_BYTES = 80
local MAX_CLONE_NODES = 5000
local ROOT_NAME = "game"
local ATTR_LETTERS = { "A", "R", "S", "H", "I", "O", "X", "P", "U" }
local ROOT_PRIORITY = {
    "workspace", "players", "replicatedstorage", "lighting", "startergui",
    "starterplayer", "starterpack", "serverstorage", "serverscriptservice",
    "soundservice", "textchatservice", "teams", "chat", "localizationservice",
    "script context", "coregui", "run service",
}

local buildTime = os.date("%Y/%m/%d %H:%M:%S")
local totalNodes = 0
local limitReached = false

local function parentPathOfLocal(path)
    if not path then return ROOT_NAME end
    local p = tostring(path):gsub("/", "\\"):gsub("\\+$", "")
    if p == "" or p == ROOT_NAME then return ROOT_NAME end
    local parent = p:match("^(.*)\\[^\\]+$")
    if not parent or parent == "" then return ROOT_NAME end
    return parent
end

local function stripQuotesLocal(s)
    s = trim(s or "")
    if #s >= 2 and s:sub(1, 1) == '"' and s:sub(-1) == '"' then
        s = s:sub(2, -2)
    end
    return s
end

local function sortNodeChildren(node)
    table.sort(node.children, function(a, b)
        local an, bn = a.name:lower(), b.name:lower()
        if an == bn then return a.cls < b.cls end
        return an < bn
    end)
end

local function copyAttr(a)
    local out = {}
    for k, v in pairs(a or {}) do out[k] = v end
    return out
end

local function sanitizeName(raw)
    if type(raw) ~= "string" then raw = "" end
    raw = raw:gsub("[%z\1-\31\127]", "_")
    raw = raw:gsub('[\\/:*?"<>|]', "_")
    raw = raw:gsub("^%s+", ""):gsub("%s+$", "")
    if #raw > MAX_NAME_BYTES then
        raw = raw:sub(1, MAX_NAME_BYTES)
        while #raw > 0 and not utf8.len(raw) do
            raw = raw:sub(1, -2)
        end
    end
    if not utf8.len(raw) then
        raw = raw:gsub("[\128-\255]", "_")
    end
    if raw == "" or raw == "." or raw == ".." then raw = "Instance" end
    return raw
end

local root = {
    name = ROOT_NAME,
    cls = "DataModel",
    path = ROOT_NAME,
    parent = nil,
    children = {},
    byName = {},
    attr = { A = true },
    virtual = false,
    truncated = false,
    depth = 0,
    inst = game,
}

local function nextUniqueName(parent, desired)
    local cand = desired
    if parent.byName[cand:lower()] then
        local base = desired
        local suffix = 2
        repeat
            cand = base .. "#" .. tostring(suffix)
            suffix = suffix + 1
        until not parent.byName[cand:lower()]
    end
    return cand
end

local function readInstMeta(inst)
    local okN, rawName = pcall(function() return inst.Name end)
    local okC, cls = pcall(function() return inst.ClassName end)
    if not okC or type(cls) ~= "string" or cls == "" then cls = "Instance" end
    if not okN or type(rawName) ~= "string" then rawName = "Instance" end
    return rawName, cls
end

local function buildChildMetaList(kids)
    local list = {}
    for i = 1, #kids do
        local k = kids[i]
        local rawName, cls = readInstMeta(k)
        list[i] = { inst = k, rawName = rawName, cls = cls }
    end
    table.sort(list, function(a, b)
        local al, bl = a.rawName:lower(), b.rawName:lower()
        if al == bl then return a.cls < b.cls end
        return al < bl
    end)
    return list
end

local function buildSubtree(inst, parent, depth, rawName, cls)
    if totalNodes >= MAX_NODES then
        limitReached = true
        parent.truncated = true
        return nil
    end
    if rawName == nil or cls == nil then
        rawName, cls = readInstMeta(inst)
    end
    local name = nextUniqueName(parent, sanitizeName(rawName))
    totalNodes = totalNodes + 1
    local node = {
        name = name,
        origName = (rawName ~= name and rawName ~= "") and rawName or nil,
        cls = cls,
        path = parent.path .. "\\" .. name,
        parent = parent,
        children = {},
        byName = {},
        attr = { A = true },
        virtual = false,
        truncated = false,
        depth = depth,
        inst = inst,
    }
    parent.children[#parent.children + 1] = node
    parent.byName[name:lower()] = node
    if depth >= MAX_DEPTH then
        node.truncated = true
        return node
    end
    local okKids, kids = pcall(function() return inst:GetChildren() end)
    if okKids and type(kids) == "table" and #kids > 0 then
        local list = buildChildMetaList(kids)
        for _, k in ipairs(list) do
            if totalNodes >= MAX_NODES then
                limitReached = true
                node.truncated = true
                break
            end
            buildSubtree(k.inst, node, depth + 1, k.rawName, k.cls)
        end
    end
    return node
end

do
    local okC, rootCls = pcall(function() return game.ClassName end)
    if okC and type(rootCls) == "string" and rootCls ~= "" then root.cls = rootCls end
    local okKids, kids = pcall(function() return game:GetChildren() end)
    if okKids and type(kids) == "table" then
        local priority = {}
        for i, name in ipairs(ROOT_PRIORITY) do priority[name] = i end
        local list = buildChildMetaList(kids)
        table.sort(list, function(a, b)
            local pa, pb = priority[a.rawName:lower()], priority[b.rawName:lower()]
            if pa and pb then return pa < pb end
            if pa then return true end
            if pb then return false end
            local al, bl = a.rawName:lower(), b.rawName:lower()
            if al == bl then return a.cls < b.cls end
            return al < bl
        end)
        for _, k in ipairs(list) do
            if totalNodes >= MAX_NODES then
                limitReached = true
                root.truncated = true
                break
            end
            buildSubtree(k.inst, root, 1, k.rawName, k.cls)
        end
    else
        root.truncated = true
    end
    sortNodeChildren(root)
end

local function fsGetNode(path)
    if path == nil then return nil end
    local p = tostring(path):gsub("/", "\\")
    p = p:gsub("^\\+", ""):gsub("\\+$", "")
    if p == "" then return root end
    local parts = {}
    for seg in p:gmatch("[^\\]+") do parts[#parts + 1] = seg end
    if #parts == 0 then return root end
    local idx = 1
    if parts[1]:lower() == ROOT_NAME then idx = 2 end
    local cur = root
    for i = idx, #parts do
        local seg = parts[i]
        if seg == "." then
            -- stay
        elseif seg == ".." then
            cur = cur.parent or root
        else
            cur = cur.byName[seg:lower()]
            if not cur then return nil end
        end
    end
    return cur
end

local currentDir

local function resolveInternal(session, raw)
    local s = trim(raw or "")
    s = s:gsub('"', "")
    s = trim(s)
    if s == "" then
        local cur = session and currentDir(session) or root
        return cur, nil, cur.path
    end
    s = s:gsub("/", "\\")
    if s:match("^%a:") then return nil, "drive", s end
    local leadingSlash = s:sub(1, 1) == "\\"
    local rest = s:gsub("^\\+", "")
    local segs = {}
    for seg in rest:gmatch("[^\\]+") do segs[#segs + 1] = seg end
    local cur = root
    local beginIdx = 1
    if leadingSlash then
        cur = root
        if segs[1] and segs[1]:lower() == ROOT_NAME then beginIdx = 2 end
    elseif segs[1] and segs[1]:lower() == ROOT_NAME then
        cur = root
        beginIdx = 2
    else
        cur = session and currentDir(session) or root
    end
    for i = beginIdx, #segs do
        local seg = segs[i]
        if seg == "." then
            -- stay
        elseif seg == ".." then
            cur = cur.parent or root
        else
            local nxt = cur.byName[seg:lower()]
            if not nxt then
                local full = cur.path
                for j = i, #segs do full = full .. "\\" .. segs[j] end
                return nil, "missing", full
            end
            cur = nxt
        end
    end
    return cur, nil, cur.path
end

currentDir = function(session)
    if not session then return root end
    local cur = fsGetNode(session.cwd)
    if cur then return cur end
    local p = session.cwd or ROOT_NAME
    local guard = 0
    while guard < 1000 do
        local nextP = parentPathOfLocal(p)
        cur = fsGetNode(nextP)
        if cur then
            session.cwd = cur.path
            return cur
        end
        if nextP == p then break end
        p = nextP
        guard = guard + 1
    end
    session.cwd = root.path
    return root
end

local function fsResolveNode(session, raw)
    local node, err, p = resolveInternal(session, raw)
    if node then return node, nil, node.path end
    return nil, err or "missing", p
end

local function fsResolvePath(session, raw)
    local node, err, p = resolveInternal(session, raw)
    if node then return node.path end
    return nil, err, p
end

local function parseArgs(str)
    local out, cur = {}, {}
    local inq, has = false, false
    local text = str or ""
    for i = 1, #text do
        local ch = text:sub(i, i)
        if ch == '"' then
            inq = not inq
            has = true
        elseif (ch == " " or ch == "\t") and not inq then
            if has or #cur > 0 then
                out[#out + 1] = table.concat(cur)
                cur = {}
                has = false
            end
        else
            cur[#cur + 1] = ch
            has = true
        end
    end
    if has or #cur > 0 then out[#out + 1] = table.concat(cur) end
    return out
end

local function sortedChildren(node, includeHidden)
    local out = {}
    if not node or not node.children then return out end
    for _, ch in ipairs(node.children) do
        if includeHidden or not (ch.attr and ch.attr.H) then
            out[#out + 1] = ch
        end
    end
    return out
end

local function validNodeName(name)
    if type(name) ~= "string" then return false end
    if name == "" or name == "." or name == ".." then return false end
    if #name > MAX_NAME_BYTES then return false end
    if not utf8.len(name) then return false end
    if name:find('[\\/:*?"<>|]') then return false end
    if name:match("^%s") or name:match("%s$") then return false end
    for i = 1, #name do
        local b = name:byte(i)
        if b < 32 or b == 127 then return false end
    end
    return true
end

local function refreshPaths(node)
    if not node then return end
    local stack = { node }
    while #stack > 0 do
        local n = table.remove(stack)
        if n.parent then
            n.path = n.parent.path .. "\\" .. n.name
            n.depth = n.parent.depth + 1
        else
            n.path = n.name
            n.depth = 0
        end
        for i = 1, #n.children do stack[#stack + 1] = n.children[i] end
    end
end

local function detach(node)
    local p = node and node.parent
    if not p then return false end
    if p.byName[node.name:lower()] == node then
        p.byName[node.name:lower()] = nil
    end
    for i = #p.children, 1, -1 do
        if p.children[i] == node then
            table.remove(p.children, i)
            break
        end
    end
    node.parent = nil
    return true
end

local function isAttached(node)
    local cur = node
    local guard = 0
    while cur and guard < 1000 do
        if cur == root then return true end
        cur = cur.parent
        guard = guard + 1
    end
    return false
end

local function attach(parent, child, name)
    if not parent or not child then return false end
    if child == root then return false end
    name = name or child.name
    detach(child)
    child.name = name
    child.parent = parent
    parent.children[#parent.children + 1] = child
    parent.byName[name:lower()] = child
    sortNodeChildren(parent)
    refreshPaths(child)
    return true
end

local function renameNode(node, newName)
    if not node or node == root then return false, "root" end
    if not validNodeName(newName) then return false, "invalid" end
    local p = node.parent
    if not p then return false, "detached" end
    local key = newName:lower()
    local existing = p.byName[key]
    if existing and existing ~= node then return false, "exists" end
    local oldKey = node.name:lower()
    if p.byName[oldKey] == node then p.byName[oldKey] = nil end
    node.name = newName
    p.byName[key] = node
    sortNodeChildren(p)
    refreshPaths(node)
    return true
end

local function makeNode(name, cls, parent)
    local node = {
        name = name,
        cls = cls or "Folder",
        path = parent and (parent.path .. "\\" .. name) or name,
        parent = parent,
        children = {},
        byName = {},
        attr = { A = true },
        virtual = true,
        truncated = false,
        depth = parent and (parent.depth + 1) or 0,
        inst = nil,
        _props = { Archivable = "true" },
    }
    if parent then
        parent.children[#parent.children + 1] = node
        parent.byName[name:lower()] = node
        sortNodeChildren(parent)
    end
    return node
end

local function uniqueName(parent, desired)
    return nextUniqueName(parent, desired)
end

local function isDescendant(node, ancestor)
    local cur = node
    local guard = 0
    while cur and guard < 1000 do
        if cur == ancestor then return true end
        cur = cur.parent
        guard = guard + 1
    end
    return false
end

local function isContainerNode(node)
    if not node then return false end
    return #node.children > 0 or node.cls == "Folder"
end

local function cloneSubtree(src, dstParent, desiredName, opts)
    opts = opts or {}
    local maxNodes = opts.maxNodes or MAX_CLONE_NODES
    local maxDepth = opts.maxDepth
    local counter = { n = 0, truncated = false }
    local function cloneRec(s, parent, name, relDepth)
        if counter.n >= maxNodes then
            counter.truncated = true
            if parent then parent.truncated = true end
            return nil
        end
        counter.n = counter.n + 1
        local props = nil
        if s._props then
            props = {}
            for k, v in pairs(s._props) do props[k] = v end
        end
        local node = {
            name = name,
            origName = s.origName,
            cls = s.cls,
            path = parent.path .. "\\" .. name,
            parent = parent,
            children = {},
            byName = {},
            attr = copyAttr(s.attr),
            virtual = true,
            truncated = false,
            depth = parent.depth + 1,
            inst = nil,
            _props = props,
            _cloneOf = s.cls,
        }
        parent.children[#parent.children + 1] = node
        parent.byName[name:lower()] = node
        local allowChildren = (#s.children > 0) and (maxDepth == nil or relDepth < maxDepth)
        if allowChildren then
            for _, ch in ipairs(s.children) do
                if counter.n >= maxNodes then
                    node.truncated = true
                    counter.truncated = true
                    break
                end
                cloneRec(ch, node, ch.name, relDepth + 1)
            end
            sortNodeChildren(node)
        elseif maxDepth == nil and #s.children > 0 then
            node.truncated = true
            counter.truncated = true
        end
        return node
    end
    local rootName = desiredName or nextUniqueName(dstParent, src.name)
    local clone = cloneRec(src, dstParent, rootName, 0)
    sortNodeChildren(dstParent)
    return clone, counter.n, counter.truncated
end

local function subtreeHasReadOnly(node, skipRoot)
    local stack = { node }
    while #stack > 0 do
        local n = table.remove(stack)
        if not (skipRoot and n == node) and n.attr and n.attr.R then
            return true, n
        end
        for i = 1, #n.children do stack[#stack + 1] = n.children[i] end
    end
    return false, nil
end

local function relPath(node, base)
    if not node then return "" end
    if not base then return node.path end
    if node == base then return "." end
    local prefix = base.path .. "\\"
    if node.path:sub(1, #prefix) == prefix then
        return node.path:sub(#prefix + 1)
    end
    return node.path
end

local function hasWildcard(s)
    return type(s) == "string" and (s:find("*", 1, true) ~= nil or s:find("?", 1, true) ~= nil)
end

local function wildcardMatch(text, pat)
    text = tostring(text or ""):lower()
    pat = tostring(pat or ""):lower()
    if pat == "*" or pat == "*.*" then return true end
    local out = { "^" }
    for i = 1, #pat do
        local ch = pat:sub(i, i)
        if ch == "*" then
            out[#out + 1] = ".*"
        elseif ch == "?" then
            out[#out + 1] = "."
        else
            out[#out + 1] = ch:gsub("([%%%^%$%(%)%.%[%]%+%-])", "%%%1")
        end
    end
    out[#out + 1] = "$"
    local ok, res = pcall(string.match, text, table.concat(out))
    return ok and res ~= nil
end

local function splitDirPattern(spec)
    local s = tostring(spec or ""):gsub("/", "\\")
    local dirPart, namePart = s:match("^(.*)\\([^\\]*)$")
    if not dirPart then return "", s end
    if dirPart == "" then dirPart = "\\" end
    return dirPart, namePart
end

local function resolveTargets(session, spec, opts)
    opts = opts or {}
    local raw = trim(spec or "")
    raw = raw:gsub('"', "")
    local baseDir, pattern = splitDirPattern(raw)
    if hasWildcard(pattern) then
        local baseNode, err, rp
        if baseDir == "" then
            baseNode = currentDir(session)
        elseif baseDir == "\\" then
            baseNode = root
        else
            baseNode, err, rp = resolveInternal(session, baseDir)
        end
        if not baseNode then
            return {}, nil, pattern, false, err or "missing", rp or raw
        end
        local out, seen = {}, {}
        local function addMatch(ch)
            if not seen[ch] then
                seen[ch] = true
                out[#out + 1] = ch
            end
        end
        local function walk(node)
            for _, ch in ipairs(node.children) do
                local visible = opts.includeHidden or not (ch.attr and ch.attr.H)
                if visible then
                    if wildcardMatch(ch.name, pattern) then addMatch(ch) end
                    walk(ch)
                end
            end
        end
        if opts.recursive then
            walk(baseNode)
        else
            for _, ch in ipairs(baseNode.children) do
                if (opts.includeHidden or not (ch.attr and ch.attr.H)) and wildcardMatch(ch.name, pattern) then
                    addMatch(ch)
                end
            end
        end
        return out, baseNode, pattern, false, nil, nil
    end
    local node, err, rp = resolveInternal(session, raw)
    if not node then
        return {}, nil, pattern, true, err or "missing", rp or raw
    end
    return { node }, node.parent or node, pattern, true, nil, nil
end

local PROP_KEYS = {
    "Archivable", "Value", "Enabled", "Disabled", "Visible", "Text", "PlaceholderText",
    "Position", "Size", "CFrame", "Anchored", "CanCollide", "CanTouch", "CanQuery",
    "Transparency", "Reflectance", "Material", "Color", "BrickColor", "Shape",
    "CastShadow", "Massless", "Health", "MaxHealth", "WalkSpeed", "JumpPower",
    "JumpHeight", "HipHeight", "AutoRotate", "DisplayName", "UserId", "Character",
    "Team", "TeamColor", "Neutral", "FieldOfView", "Brightness", "ClockTime",
    "TimeOfDay", "GeographicLatitude", "Ambient", "OutdoorAmbient", "GlobalShadows",
    "FogEnd", "FogStart", "FogColor", "Volume", "SoundId", "Looped", "Playing",
    "PlaybackSpeed", "RollOffMaxDistance", "RollOffMinDistance", "Image",
    "ImageColor3", "ImageTransparency", "ScaleType", "SliceCenter", "Rotation",
    "BackgroundColor3", "BackgroundTransparency", "BorderColor3", "BorderSizePixel",
    "TextColor3", "TextSize", "Font", "FontFace", "TextScaled", "TextWrapped",
    "TextXAlignment", "TextYAlignment", "ZIndex", "LayoutOrder", "AnchorPoint",
    "AutomaticSize", "ClipsDescendants", "Active", "Selectable", "Texture",
    "TextureId", "Face", "StudsPerTileU", "StudsPerTileV", "MeshId", "Scale",
    "Offset", "Resolution", "CollisionFidelity", "RenderFidelity", "Source",
    "RequiresHandle", "RunContext", "Adornee", "AlwaysOnTop", "LightInfluence",
    "Intensity", "Range", "Angle", "MaxDistance", "MaxAngle", "MinDistance",
    "MinAngle", "UpperAngle", "TwistLowerAngle", "TwistUpperAngle", "Restitution",
    "Friction", "Density", "FrictionWeight", "Elasticity", "Attachment0",
    "Attachment1", "Length", "Width", "CurveSize0", "CurveSize1", "LimitEnabled",
    "LimitsEnabled", "PrimaryPart", "WorldPivot", "ModelStreamingMode",
    "LevelOfDetail", "CollisionGroup", "AudioCanCollide", "PlaceId", "GameId",
    "CreatorId", "JobId", "Workspace", "MaxPlayers", "RespawnTime", "Gravity",
    "MaxSlopeAngle",
}

local function oneLineValue(s)
    s = tostring(s or "")
    s = s:gsub("\r", ""):gsub("\n", "\\n"):gsub("\t", "    ")
    if #s > 220 then
        s = s:sub(1, 220)
        while #s > 0 and not utf8.len(s) do s = s:sub(1, -2) end
        s = s .. "..."
    end
    return s
end

local function serializeValue(v, depth)
    depth = depth or 0
    local tv = type(v)
    if tv == "string" then
        return v
    elseif tv == "number" or tv == "boolean" then
        return tostring(v)
    elseif tv == "table" then
        if depth >= 2 then return "{...}" end
        local keys = {}
        for k in pairs(v) do keys[#keys + 1] = k end
        table.sort(keys, function(a, b) return tostring(a):lower() < tostring(b):lower() end)
        local parts = {}
        for i, k in ipairs(keys) do
            if i > 16 then parts[#parts + 1] = "..."; break end
            local okv, sv = pcall(serializeValue, v[k], depth + 1)
            parts[#parts + 1] = tostring(k) .. "=" .. (okv and sv or "?")
        end
        return "{" .. table.concat(parts, ", ") .. "}"
    elseif tv == "function" or tv == "thread" then
        return "<" .. tv .. ">"
    end
    local ok, s = pcall(tostring, v)
    return ok and s or ("<" .. tv .. ">")
end

local function propToString(v)
    local ok, s = pcall(serializeValue, v, 0)
    return oneLineValue(ok and s or tostring(v))
end

local function captureProps(node)
    if node._props then return node._props end
    local props = {}
    if node.inst then
        for _, k in ipairs(PROP_KEYS) do
            if props[k] == nil then
                local key = k
                local ok, v = pcall(function() return node.inst[key] end)
                if ok and v ~= nil then
                    local tv = type(v)
                    if tv ~= "function" and tv ~= "thread" then
                        props[key] = propToString(v)
                    end
                end
            end
        end
        local okA, attrs = pcall(function() return node.inst:GetAttributes() end)
        if okA and type(attrs) == "table" and next(attrs) ~= nil then
            props.Attributes = propToString(attrs)
        end
        local okT, tags = pcall(function() return node.inst:GetTags() end)
        if okT and type(tags) == "table" and #tags > 0 then
            local list = {}
            for i = 1, #tags do list[i] = tostring(tags[i]) end
            table.sort(list)
            props.Tags = table.concat(list, ", ")
        end
    else
        props.Archivable = "true"
    end
    node._props = props
    return props
end

local function attrSummary(node)
    local a = node.attr or {}
    local out = {}
    for _, k in ipairs(ATTR_LETTERS) do
        if a[k] then out[#out + 1] = k end
    end
    if #out == 0 then return "(none)" end
    return table.concat(out)
end

local function formatAttrLine(node)
    local a = node.attr or {}
    local s = (a.A and "A" or " ") .. "  "
        .. (a.S and "S" or " ") .. (a.H and "H" or " ") .. (a.R and "R" or " ")
        .. "  " .. (a.I and "I" or " ")
        .. (a.O and "O" or " ") .. (a.X and "X" or " ") .. (a.P and "P" or " ") .. (a.U and "U" or " ")
    return s .. string.rep(" ", math.max(0, 21 - #s)) .. node.path
end

local function getPropLines(node)
    local props = captureProps(node)
    local lines = {}
    local function add(k, v)
        lines[#lines + 1] = string.format("%-18s: %s", k, tostring(v))
    end
    add("Name", node.name .. " [" .. node.cls .. "]")
    if node.origName then add("OriginalName", node.origName) end
    add("FullName", node.path)
    add("Parent", node.parent and (node.parent.path .. " [" .. node.parent.cls .. "]") or "(root)")
    add("Children", tostring(#node.children) .. (node.truncated and " (truncated)" or ""))
    add("Attributes", attrSummary(node))
    add("Virtual", node.virtual and "true" or "false")
    if node._cloneOf then add("CloneOf", node._cloneOf) end
    add("SnapshotTime", buildTime)
    lines[#lines + 1] = "-- properties --"
    local keys = {}
    for k in pairs(props) do
        if k ~= "Name" and k ~= "ClassName" and k ~= "Parent" then keys[#keys + 1] = k end
    end
    table.sort(keys, function(a, b) return a:lower() < b:lower() end)
    for _, k in ipairs(keys) do add(k, props[k]) end
    return lines
end

local function searchLines(node)
    local body = getPropLines(node)
    local out = {}
    for i = 1, #body do out[i] = body[i] end
    return out
end

getNode = fsGetNode
resolvePath = fsResolvePath
resolveNode = fsResolveNode
stripQuotes = stripQuotesLocal

fsapi = {
    ROOT_NAME = ROOT_NAME,
    MAX_NODES = MAX_NODES,
    MAX_CLONE_NODES = MAX_CLONE_NODES,
    ATTR_LETTERS = ATTR_LETTERS,
    buildTime = buildTime,
    getRoot = function() return root end,
    totalNodes = function() return totalNodes end,
    limitReached = function() return limitReached end,
    getNode = fsGetNode,
    resolvePath = fsResolvePath,
    resolveNode = fsResolveNode,
    stripQuotes = stripQuotesLocal,
    parentPathOf = parentPathOfLocal,
    displayParent = function(path)
        local p = parentPathOfLocal(path)
        local n = fsGetNode(p)
        return n and n.path or p
    end,
    currentDir = currentDir,
    displayPathFromCwd = function(session, node)
        local cwd = currentDir(session)
        if node ~= cwd and isDescendant(node, cwd) then
            return relPath(node, cwd)
        end
        return node.path
    end,
    parseArgs = parseArgs,
    children = sortedChildren,
    displayName = function(node) return node.name .. " [" .. node.cls .. "]" end,
    refreshPaths = refreshPaths,
    detach = detach,
    attach = attach,
    sortChildren = sortNodeChildren,
    uniqueName = uniqueName,
    validNodeName = validNodeName,
    renameNode = renameNode,
    makeNode = makeNode,
    copyAttr = copyAttr,
    cloneSubtree = cloneSubtree,
    isDescendant = isDescendant,
    isContainer = isContainerNode,
    isAttached = isAttached,
    subtreeHasReadOnly = subtreeHasReadOnly,
    relPath = relPath,
    wildcardMatch = wildcardMatch,
    hasWildcard = hasWildcard,
    splitDirPattern = splitDirPattern,
    resolveTargets = resolveTargets,
    captureProps = captureProps,
    getPropLines = getPropLines,
    searchLines = searchLines,
    valueToString = propToString,
    attrSummary = attrSummary,
    formatAttrLine = formatAttrLine,
}
end


--==========================================================================
-- 環境變數與日期時間
--==========================================================================
local function envSet(env, name, value)
    env[name:lower()] = { name = name, value = value }
end

local function envGet(env, name)
    local e = env[name:lower()]
    return e and e.value or nil
end

local function makeEnv()
    return {}
end

local WEEKDAYS = { "週日", "週一", "週二", "週三", "週四", "週五", "週六" }

local function getDateTime()
    local t = os.date("*t")
    local dateStr = string.format("%04d/%02d/%02d", t.year, t.month, t.day)
    local wd = WEEKDAYS[t.wday] or "週日"
    local period = (t.hour < 12) and "上午" or "下午"
    local h12 = t.hour % 12
    if h12 == 0 then h12 = 12 end
    local hm = string.format("%02d:%02d", h12, t.min)
    local hms = string.format("%02d:%02d:%02d.%02d", h12, t.min, t.sec, math.floor((t.sec % 1) * 100))
    return {
        date = dateStr,
        weekday = wd,
        dateFull = dateStr .. " " .. wd,
        period = period,
        time = hm,
        timeStr = period .. " " .. hm,
        timeFull = hms,
    }
end

local function expandVars(session, str)
    if not str or not str:find("%%") then return str end
    local ok, res = pcall(function()
        return (str:gsub("%%([^%%]+)%%", function(name)
            local v = envGet(session.env, name)
            if v ~= nil then return v end
            local up = name:upper()
            if up == "CD" then return session.cwd end
            if up == "DATE" then return getDateTime().date end
            if up == "TIME" then return getDateTime().timeStr end
            if up == "RANDOM" then return tostring(math.random(0, 32767)) end
            if up == "ERRORLEVEL" then return tostring(session.errorlevel or 0) end
            return "%" .. name .. "%"
        end))
    end)
    return ok and res or str
end

--==========================================================================
-- Session（每個分頁一個）
--==========================================================================
local sessions = {}
local activeIndex = 1
local renderDirty = true
local function invalidateRender()
    renderDirty = true
end

local function newSession()
    local env = makeEnv()
    local s = {
        id = #sessions + 1,
        lines = {},
        cwd = "game",
        drive = "game",
        fgIndex = nil,
        bgIndex = nil,
        fg = nil,
        bg = nil,
        title = DEFAULT_TAB_TITLE,
        input = "",
        caret = 0,
        history = {},
        histIndex = 0,
        histDraft = "",
        busy = false,
        cancelFlag = false,
        pending = nil,
        viewTop = 1,
        autoFollow = true,
        followTop = 1,
        followBlank = false,
        _trimVersion = 0,
        codepage = 950,
        env = env,
        promptTemplate = "Client$G",
        completion = nil,
        nested = 0,
        lastInputTime = 0,
        errorlevel = 0,
        _lineVersion = 0,
    }
    return s
end

local function addLine(s, text)
    if not s then return end
    text = tostring(text or ""):gsub("\r", ""):gsub("\t", "    ")
    s.lines[#s.lines + 1] = { text = text }
    if #s.lines > SCROLLBACK_MAX then
        table.remove(s.lines, 1)
        s._trimVersion = (s._trimVersion or 0) + 1
    end
    s._lineVersion = (s._lineVersion or 0) + 1
    s.autoFollow = true
    invalidateRender()
end

local function addLines(s, text)
    local list = splitLines(text)
    for _, l in ipairs(list) do
        addLine(s, l)
    end
    if #list == 0 then
        -- 空字串不產生任何行
    end
end

local function promptFor(s)
    local tpl = s.promptTemplate or "Client$G"
    local out = {}
    local i = 1
    while i <= #tpl do
        local c = tpl:sub(i, i)
        if c == "$" and i < #tpl then
            local n = tpl:sub(i + 1, i + 1):upper()
            local rep
            if n == "P" then rep = s.cwd
            elseif n == "G" then rep = ">"
            elseif n == "N" then rep = s.drive
            elseif n == "Q" then rep = "="
            elseif n == "$" then rep = "$"
            elseif n == "S" then rep = " "
            elseif n == "L" then rep = "<"
            elseif n == "B" then rep = "|"
            elseif n == "T" then rep = getDateTime().timeStr
            elseif n == "D" then rep = getDateTime().date
            elseif n == "V" then rep = "Windows 11"
            elseif n == "A" then rep = "&"
            elseif n == "H" then
                if #out > 0 then table.remove(out) end
                rep = ""
            elseif n == "_" then rep = ""
            else rep = "$" .. n end
            out[#out + 1] = rep
            i = i + 2
        else
            out[#out + 1] = c
            i = i + 1
        end
    end
    return table.concat(out)
end

-- caret：以「字元」為單位（0 = 最前面）
local function byteLenForCaret(text, caret)
    if caret <= 0 then return 0 end
    local n, count = 0, 0
    for p, code in utf8.codes(text) do
        if count >= caret then break end
        n = p + charLen(code) - 1
        count = count + 1
    end
    return n
end

-- Roblox TextBox.CursorPosition（位元組位置，1 起算）→ 字元 caret
local function caretFromCursor(text, cp)
    local off = math.clamp((cp or 1) - 1, 0, #text)
    local chars, p = 0, 1
    while p <= #text do
        local ok, code = pcall(utf8.codepoint, text, p)
        if not ok then break end
        local len = charLen(code)
        if p + len - 1 <= off then
            chars = chars + 1
            p = p + len
        else
            break
        end
    end
    return chars
end

--==========================================================================
-- cmd 指令實作
--==========================================================================
local syncBusyState = function() end
local updateTabTitles = function() end
local closeTabAt = function() end
local requestFocus = function() end
local openNewTab, closeMenu, showSettings, hideSettings, minimizeWindow, toggleMaximize, closeWindow, restoreFromChip, toggleMenu
local runCommandLine
do

local function padLeftStr(s, w)
    s = tostring(s)
    return string.rep(" ", math.max(0, w - #s)) .. s
end

local function padRightStr(s, w)
    s = tostring(s)
    return s .. string.rep(" ", math.max(0, w - #s))
end

local function cmdVer(s)
    addLines(s, "\nRoblox Terminal [版本 0.0.1 Beta]\n")
end

local function cmdHelp(s, args)
    args = trim(args or "")
    if args == "" then
        addLines(s, HELP_TEXT)
        return
    end
    local target = args:match("^(%S+)")
    local up = target:upper()
    local found
    for _, line in ipairs(splitLines(HELP_TEXT)) do
        if line:match("^" .. up:gsub("(%W)", "%%%1") .. "%s") then
            found = line
            break
        end
    end
    if found then
        addLine(s, found)
        addLine(s, "")
    else
        addLine(s, "說明公用程式不支援此命令。請嘗試 \"" .. target .. " /?\"。")
        addLine(s, "")
    end
end

local function cmdCls(s)
    s.lines = {}
    s._lineVersion = (s._lineVersion or 0) + 1
    s.viewTop = 1
    s.autoFollow = true
    s.followTop = 1
    s.followBlank = false
    s.selection = nil
    invalidateRender()
end

local function cmdEcho(s, args, dotMode)
    if dotMode then
        addLine(s, args or "")
        return
    end
    if args == nil or args == "" then
        addLine(s, "ECHO 已啟動。")
        return
    end
    local low = args:lower()
    if low == "off" or low == "on" then
        return
    end
    addLine(s, args)
end

local function cmdTitle(s, args, rawRest)
    local t = trim(rawRest or "")
    if t == "" then t = DEFAULT_TAB_TITLE end
    s.title = t
    updateTabTitles()
end

local function cmdColor(s, args)
    args = trim(args or "")
    if args == "" then
        s.fgIndex, s.bgIndex = nil, nil
        s.fg, s.bg = nil, nil
        invalidateRender()
        return
    end
    if #args == 2 and args:match("^%x%x$") then
        local bg = tonumber(args:sub(1, 1), 16)
        local fg = tonumber(args:sub(2, 2), 16)
        s.bgIndex, s.fgIndex = bg, fg
        s.bg = PALETTE[bg]
        s.fg = PALETTE[fg]
        s.errorlevel = (bg == fg) and 1 or 0
        invalidateRender()
        return
    end
    addLines(s, COLOR_HELP_TEXT)
end

local MAX_CMD_OUTPUT = 500

local function addCappedLine(s, state, line)
    if state.lines >= MAX_CMD_OUTPUT then
        state.capped = true
        return false
    end
    addLine(s, line)
    state.lines = state.lines + 1
    return true
end

local function cmdCd(s, args, rawRest)
    local raw = trim(rawRest or "")
    local low = raw:lower()
    if low:sub(1, 2) == "/d" and (low:sub(3, 3) == "" or low:sub(3, 3):match("%s")) then
        raw = trim(raw:sub(3))
    end
    if stripQuotes(raw) == "/?" then
        addLine(s, "CD [/D] [path]")
        return
    end
    if raw == "" then
        addLine(s, fsapi.currentDir(s).path)
        return
    end
    local node, err = resolveNode(s, raw)
    if not node then
        if err == "drive" then
            addLine(s, "系統找不到指定的磁碟機。")
        else
            addLine(s, "系統找不到指定的路徑。")
        end
        s.errorlevel = 1
        return
    end
    s.cwd = node.path
    s.errorlevel = 0
    invalidateRender()
end

local function cmdDir(s, args)
    local showAll, bare, recursive = false, false, false
    local pathParts = {}
    for _, tok in ipairs(fsapi.parseArgs(args or "")) do
        if tok ~= "/" and tok:sub(1, 1) == "/" and #tok > 1 then
            local sw = tok:sub(2):lower()
            if sw:find("a", 1, true) then showAll = true end
            if sw:find("b", 1, true) then bare = true end
            if sw:find("s", 1, true) then recursive = true end
        else
            pathParts[#pathParts + 1] = tok
        end
    end
    local rawPath = trim(table.concat(pathParts, " "))

    local function printNotFound(parentDisplay)
        if parentDisplay then
            if not bare then
                addLine(s, " " .. parentDisplay .. " 的執行個體")
                addLine(s, "")
            end
        end
        addLine(s, "找不到檔案")
        s.errorlevel = 1
    end

    local function printNodeLine(ch)
        if bare then
            addLine(s, recursive and ch.path or ch.name)
        else
            addLine(s, "  " .. fsapi.displayName(ch))
        end
    end

    if fsapi.hasWildcard(rawPath) then
        local nodes, baseDir, pat, exact, rerr, rp = fsapi.resolveTargets(s, rawPath, { recursive = recursive, includeHidden = showAll })
        if not baseDir then
            if rerr == "drive" then
                addLine(s, "系統找不到指定的磁碟機。")
            else
                printNotFound(rp and fsapi.displayParent(rp) or s.cwd)
            end
            return
        end
        if not bare then
            addLine(s, " " .. baseDir.path .. " 的搜尋結果: " .. rawPath)
            addLine(s, "")
        end
        if #nodes == 0 then
            addLine(s, "找不到檔案")
            s.errorlevel = 1
            return
        end
        local state = { lines = 0, capped = false, count = 0 }
        for _, ch in ipairs(nodes) do
            if state.lines >= MAX_CMD_OUTPUT then state.capped = true; break end
            if bare then
                addLine(s, recursive and ch.path or ch.name)
            else
                addLine(s, "  " .. fsapi.displayName(ch) .. (recursive and ("    " .. ch.path) or ""))
            end
            state.lines = state.lines + 1
            state.count = state.count + 1
        end
        if not bare then
            if state.capped then
                addLine(s, " ... 輸出已達上限，僅顯示部分結果")
            else
                addLine(s, "  共 " .. formatNumber(state.count) .. " 個執行個體")
            end
        end
        s.errorlevel = 0
        return
    end

    local node, err, rp
    if rawPath == "" then
        node = fsapi.currentDir(s)
    else
        node, err, rp = resolveNode(s, rawPath)
    end
    if err == "drive" then
        addLine(s, "系統找不到指定的磁碟機。")
        s.errorlevel = 1
        return
    end
    if not node then
        printNotFound(rp and fsapi.displayParent(rp) or fsapi.currentDir(s).path)
        return
    end
    local root = fsapi.getRoot()
    if node ~= root and node.attr and node.attr.H and not showAll then
        printNotFound(node.parent and node.parent.path or s.cwd)
        return
    end
    local isLeaf = (node ~= root) and not fsapi.isContainer(node)
    if isLeaf then
        if bare then
            addLine(s, recursive and node.path or node.name)
        else
            addLine(s, " " .. fsapi.displayName(node) .. "  " .. node.path)
        end
        s.errorlevel = 0
        return
    end

    local state = { lines = 0, capped = false, count = 0, total = 0 }
    local function sectionHeader(dir, isTop)
        if bare then return end
        if not isTop then addLine(s, "") end
        addLine(s, " " .. dir.path .. " [" .. dir.cls .. "] 的執行個體")
        if dir.truncated then
            addLine(s, "  (部分子項目因快照上限未載入)")
        end
        addLine(s, "")
    end
    local function listSection(dir, isTop)
        sectionHeader(dir, isTop)
        local kids = fsapi.children(dir, showAll)
        for _, ch in ipairs(kids) do
            if state.lines >= MAX_CMD_OUTPUT then state.capped = true; break end
            if bare then
                addLine(s, recursive and ch.path or ch.name)
            else
                addLine(s, "  " .. fsapi.displayName(ch))
            end
            state.lines = state.lines + 1
            state.count = state.count + 1
        end
    end
    if not recursive then
        listSection(node, true)
    else
        local function walk(dir, isTop)
            if state.capped then return end
            listSection(dir, isTop)
            if state.capped then return end
            local kids = fsapi.children(dir, showAll)
            for _, ch in ipairs(kids) do
                if state.capped then break end
                if fsapi.isContainer(ch) then walk(ch, false) end
            end
        end
        walk(node, true)
    end
    if not bare then
        if state.capped then
            addLine(s, " ... 輸出已達上限，僅顯示部分結果")
        else
            addLine(s, "")
            addLine(s, "  共 " .. formatNumber(state.count) .. " 個執行個體")
        end
    end
    s.errorlevel = 0
    invalidateRender()
end


local function cmdPing(s)
    addLine(s, "pong")
end

local function cmdDate(s, args)
    local dt = getDateTime()
    if trim(args or ""):lower() == "/t" then
        addLine(s, dt.dateFull .. " ")
        return
    end
    addLine(s, "目前日期: " .. dt.dateFull)
    s.pending = {
        prompt = "輸入新日期: (年-月-日)",
        handler = function(text)
            local t = trim(text)
            if t ~= "" then s.dateOverride = t end
        end,
    }
    invalidateRender()
end

local function cmdTime(s, args)
    local dt = getDateTime()
    if trim(args or ""):lower() == "/t" then
        addLine(s, dt.timeStr)
        return
    end
    addLine(s, "目前時間: " .. dt.period .. " " .. dt.timeFull)
    s.pending = {
        prompt = "輸入新時間: ",
        handler = function(text)
            local t = trim(text)
            if t ~= "" then s.timeOverride = t end
        end,
    }
    invalidateRender()
end

local function cmdVol(s, args)
    local a = trim(args or "")
    if a ~= "" then
        if stripQuotes(a) == "/?" then
            addLine(s, "VOL [path]")
            return
        end
        if a:match("^[cC]:[/\\]?$") then a = "" end
    end
    if a ~= "" then
        local node, err = resolveNode(s, a)
        if not node then
            if err == "drive" then addLine(s, "系統找不到指定的磁碟機。") else addLine(s, "系統找不到指定的路徑。") end
            s.errorlevel = 1
            return
        end
        addLine(s, " " .. node.path .. " [" .. node.cls .. "]")
        addLine(s, " 子項目: " .. formatNumber(#node.children))
        if node.truncated then addLine(s, " (部分子項目因快照上限未載入)") end
        addLine(s, " 屬性: " .. fsapi.attrSummary(node))
        s.errorlevel = 0
        return
    end
    local root = fsapi.getRoot()
    addLine(s, " 磁碟區 C 中的磁碟是 Roblox DataModel 快照")
    addLine(s, " 磁碟區序號:  0CE2-8A7E")
    addLine(s, " 根路徑:      " .. root.path .. " [" .. root.cls .. "]")
    addLine(s, " 快照時間:    " .. fsapi.buildTime)
    local limitText = fsapi.limitReached() and (" (已達上限 " .. formatNumber(fsapi.MAX_NODES) .. ")") or ""
    addLine(s, " 執行個體數:  " .. formatNumber(fsapi.totalNodes()) .. limitText)
    addLine(s, " 子項目數:    " .. formatNumber(#root.children))
    if root.truncated then addLine(s, " (部分子項目因快照上限未載入)") end
    s.errorlevel = 0
end


local function cmdSet(s, args)
    local a = trim(args or "")
    if #a >= 2 and a:sub(1, 1) == '"' and a:sub(-1) == '"' then
        a = a:sub(2, -2)
    end
    if a == "" then
        local list = {}
        for _, e in pairs(s.env) do list[#list + 1] = e end
        table.sort(list, function(x, y) return x.name:lower() < y.name:lower() end)
        for _, e in ipairs(list) do
            addLine(s, e.name .. "=" .. e.value)
        end
        return
    end
    local eq = a:find("=", 1, true)
    if eq then
        local name = a:sub(1, eq - 1)
        local value = a:sub(eq + 1)
        if value == "" then
            s.env[name:lower()] = nil
        else
            envSet(s.env, name, value)
        end
        return
    end
    local list = {}
    local prefix = a:lower()
    for _, e in pairs(s.env) do
        if e.name:lower():sub(1, #prefix) == prefix then list[#list + 1] = e end
    end
    if #list == 0 then
        addLine(s, "環境變數 " .. a .. " 未定義")
        return
    end
    table.sort(list, function(x, y) return x.name:lower() < y.name:lower() end)
    for _, e in ipairs(list) do
        addLine(s, e.name .. "=" .. e.value)
    end
end

local function cmdPath(s, args)
    local a = trim(args or "")
    if a == "" then
        addLine(s, "PATH=" .. (envGet(s.env, "Path") or ""))
        return
    end
    if a == ";" then a = "" end
    envSet(s.env, "Path", a)
end

local function cmdPrompt(s, rawRest)
    local a = rawRest or ""
    if trim(a) == "" then
        s.promptTemplate = "Client$G"
        envSet(s.env, "PROMPT", "Client$G")
    else
        a = a:gsub("^%s+", "")
        s.promptTemplate = a
        envSet(s.env, "PROMPT", a)
    end
    invalidateRender()
end

local function cmdTasklist(s)
    for _, l in ipairs(TASKLIST_LINES) do addLine(s, l) end
end

local function cmdTree(s, args)
    local showHidden = false
    local parts = {}
    for _, tok in ipairs(fsapi.parseArgs(args or "")) do
        if tok ~= "/" and tok:sub(1, 1) == "/" and #tok > 1 then
            local sw = tok:sub(2):lower()
            if sw:find("a", 1, true) then showHidden = true end
        else
            parts[#parts + 1] = tok
        end
    end
    local rawPath = trim(table.concat(parts, " "))
    local node, err
    if rawPath == "" then
        node = fsapi.currentDir(s)
    else
        node, err = resolveNode(s, rawPath)
    end
    if not node then
        if err == "drive" then addLine(s, "系統找不到指定的磁碟機。") else addLine(s, "系統找不到指定的路徑。") end
        s.errorlevel = 1
        return
    end
    local state = { lines = 0, capped = false }
    addLine(s, " " .. node.path .. " [" .. node.cls .. "] 的執行個體樹狀結構")
    addCappedLine(s, state, fsapi.displayName(node))
    local function walk(dir, prefix)
        if state.capped then return end
        local kids = fsapi.children(dir, showHidden)
        for i, ch in ipairs(kids) do
            if state.lines >= MAX_CMD_OUTPUT then state.capped = true; break end
            local last = (i == #kids)
            addCappedLine(s, state, prefix .. (last and "└─" or "├─") .. fsapi.displayName(ch))
            if state.capped then break end
            if #ch.children > 0 then
                walk(ch, prefix .. (last and "   " or "│  "))
            end
        end
    end
    if node == fsapi.getRoot() or #node.children > 0 then
        walk(node, "")
    end
    if state.capped then addLine(s, " ... 輸出已達上限，僅顯示部分結果") end
    s.errorlevel = 0
end

local function cmdType(s, args)
    local raw = trim(args or "")
    if stripQuotes(raw) == "/?" then
        addLine(s, "TYPE [path]")
        return
    end
    if raw == "" or stripQuotes(raw) == "" then
        addLine(s, "命令語法不正確。")
        s.errorlevel = 1
        return
    end
    local node, err = resolveNode(s, raw)
    if not node then
        if err == "drive" then addLine(s, "系統找不到指定的磁碟機。") else addLine(s, "系統找不到指定的檔案。") end
        s.errorlevel = 1
        return
    end
    for _, line in ipairs(fsapi.getPropLines(node)) do addLine(s, line) end
    s.errorlevel = 0
    invalidateRender()
end

local function runConfirmQueue(s, jobs, askFn, execFn, doneFn)
    local i = 0
    local state = { all = false, count = 0, movedFiles = 0, movedDirs = 0, skipped = 0, errors = 0, files = 0, ops = 0 }
    local step
    local function askJob(job, promptText)
        s.pending = {
            prompt = promptText,
            handler = function(text)
                local ans = trim(text or ""):lower()
                local c = ans:sub(1, 1)
                if c == "a" and job.allowAll then
                    state.all = true
                    execFn(job, state)
                    step()
                elseif c == "y" then
                    execFn(job, state)
                    step()
                elseif c == "n" or c == "" then
                    state.skipped = state.skipped + 1
                    step()
                else
                    addLine(s, job.allowAll and "請輸入 Y、N 或 A。" or "請輸入 Y 或 N。")
                    askJob(job, promptText)
                end
            end,
        }
        invalidateRender()
    end
    step = function()
        i = i + 1
        if i > #jobs then
            if doneFn then doneFn(state) end
            invalidateRender()
            return
        end
        local job = jobs[i]
        local promptText = nil
        if not state.all and askFn then promptText = askFn(job, state) end
        if promptText then
            askJob(job, promptText)
        else
            execFn(job, state)
            step()
        end
    end
    step()
end

local function clearReadOnlyTree(node)
    local stack = { node }
    while #stack > 0 do
        local n = table.remove(stack)
        if n.attr then n.attr.R = false end
        for i = 1, #n.children do stack[#stack + 1] = n.children[i] end
    end
end

local function removeNodeWithCwdCheck(s, node, state)
    local cur = fsapi.currentDir(s)
    if fsapi.isDescendant(cur, node) then
        addLine(s, "程序無法存取檔案，因為檔案正由另一個程序使用。")
        state.errors = state.errors + 1
        return false
    end
    if fsapi.detach(node) then
        state.count = state.count + 1
        return true
    end
    state.errors = state.errors + 1
    return false
end

local function cmdCopy(s, args)
    local toks = fsapi.parseArgs(args or "")
    if #toks == 0 then
        addLine(s, "命令語法不正確。")
        s.errorlevel = 1
        return
    end
    if toks[1] == "/?" then
        addLine(s, "COPY [/Y | /-Y] source [destination]")
        return
    end
    local overwrite = nil
    local pos = {}
    for _, tok in ipairs(toks) do
        if tok:sub(1, 1) == "/" and #tok > 1 then
            local sw = tok:sub(2):lower()
            if sw == "y" then overwrite = true
            elseif sw == "-y" then overwrite = false end
        elseif tok ~= "+" then
            pos[#pos + 1] = tok
        end
    end
    if #pos < 2 then
        addLine(s, "檔案不可以複製到檔案本身。")
        addLine(s, "複製了" .. string.format("%10d", 0) .. " 個檔案。")
        s.errorlevel = 1
        return
    end
    local destSpec = pos[#pos]:gsub("[/\\]+$", "")
    if destSpec == "" then destSpec = fsapi.ROOT_NAME end
    local hadError = false
    local sources = {}
    local totalFound = 0
    for i = 1, #pos - 1 do
        local spec = pos[i]
        local nodes, baseDir, pat, exact, rerr = fsapi.resolveTargets(s, spec, { includeHidden = false })
        if rerr then
            if rerr == "drive" then addLine(s, "系統找不到指定的磁碟機。") else addLine(s, "系統找不到指定的檔案。") end
            hadError = true
        elseif #nodes == 0 then
            if not exact then addLine(s, spec .. " ") end
            addLine(s, "系統找不到指定的檔案。")
            hadError = true
        else
            for _, n in ipairs(nodes) do
                sources[#sources + 1] = { node = n, wildcard = not exact, spec = spec }
                totalFound = totalFound + 1
            end
        end
    end
    if #sources == 0 then
        addLine(s, "複製了" .. string.format("%10d", 0) .. " 個檔案。")
        s.errorlevel = 1
        return
    end
    local destNode, derr = resolveNode(s, destSpec)
    local destExisting = destNode ~= nil
    local destParent, destName
    if not destExisting then
        if derr == "drive" then
            addLine(s, "系統找不到指定的磁碟機。")
            addLine(s, "複製了" .. string.format("%10d", 0) .. " 個檔案。")
            s.errorlevel = 1
            return
        end
        if #sources > 1 then
            addLine(s, "系統找不到指定的路徑。")
            addLine(s, "複製了" .. string.format("%10d", 0) .. " 個檔案。")
            s.errorlevel = 1
            return
        end
        local pd, pbase = fsapi.splitDirPattern(destSpec)
        if pd == "" then
            destParent = fsapi.currentDir(s)
        else
            destParent = resolveNode(s, pd)
        end
        if not destParent or not fsapi.validNodeName(pbase) then
            addLine(s, "系統找不到指定的路徑。")
            addLine(s, "複製了" .. string.format("%10d", 0) .. " 個檔案。")
            s.errorlevel = 1
            return
        end
        destName = pbase
    end
    local jobs = {}
    for _, item in ipairs(sources) do
        local src = item.node
        local tp, tname
        if destExisting then
            if src == destNode then
                addLine(s, "檔案不可以複製到檔案本身。")
                hadError = true
            elseif fsapi.isDescendant(destNode, src) then
                addLine(s, "存取被拒。")
                hadError = true
            elseif not fsapi.isContainer(src) and not fsapi.isContainer(destNode) and destNode.parent then
                -- 檔案複製到既有檔案：覆寫既有檔案
                tp, tname = destNode.parent, destNode.name
            else
                tp, tname = destNode, src.name
            end
        else
            if fsapi.isDescendant(destParent, src) then
                addLine(s, "存取被拒。")
                hadError = true
            else
                tp, tname = destParent, destName
            end
        end
        if tp then
            local existing = tp.byName[tname:lower()]
            if existing == src then
                addLine(s, "檔案不可以複製到檔案本身。")
                hadError = true
            else
                jobs[#jobs + 1] = {
                    src = src,
                    targetParent = tp,
                    targetName = tname,
                    existing = existing,
                    allowAll = true,
                    showLine = (item.wildcard or totalFound > 1 or fsapi.isContainer(src)),
                }
            end
        end
    end
    local function currentExisting(job)
        if not job.targetParent or not fsapi.isAttached(job.targetParent) then return nil end
        return job.targetParent.byName[job.targetName:lower()]
    end
    local function ask(job)
        local ex = currentExisting(job)
        if ex and ex ~= job.src and overwrite ~= true and not (ex.attr and ex.attr.R) then
            return "您要覆寫 " .. fsapi.displayPathFromCwd(s, ex) .. " 嗎? (Yes/No/All): "
        end
        return nil
    end
    local function exec(job, state)
        local ex = currentExisting(job)
        if ex then
            if ex == job.src then
                addLine(s, "檔案不可以複製到檔案本身。")
                state.errors = state.errors + 1
                return
            end
            if ex.attr and ex.attr.R then
                addLine(s, "存取被拒。")
                state.errors = state.errors + 1
                return
            end
            fsapi.detach(ex)
        end
        local clone, _, trunc = fsapi.cloneSubtree(job.src, job.targetParent, job.targetName)
        if not clone then
            addLine(s, "存取被拒。")
            state.errors = state.errors + 1
            return
        end
        state.count = state.count + 1
        if job.showLine then
            addLine(s, job.targetParent.path .. "\\" .. job.targetName)
        end
        if trunc then
            addLine(s, "... 複製已達虛擬節點上限，部分子項目未複製")
        end
    end
    local function done(state)
        addLine(s, "複製了" .. string.format("%10d", state.count) .. " 個檔案。")
        s.errorlevel = (state.errors > 0 or hadError or (state.count == 0)) and 1 or 0
    end
    runConfirmQueue(s, jobs, ask, exec, done)
end

local function cmdXcopy(s, args)
    local toks = fsapi.parseArgs(args or "")
    if #toks == 0 then
        addLine(s, "命令語法不正確。")
        s.errorlevel = 1
        return
    end
    if toks[1] == "/?" then
        addLine(s, "XCOPY source [destination] [/S [/E]] [/I] [/Q] [/Y | /-Y] [/H] [/F] [/T]")
        return
    end
    local opt = { recursive = false, empty = false, assumeDir = false, quiet = false, overwrite = nil, full = false, hidden = false, treeOnly = false }
    local pos = {}
    for _, tok in ipairs(toks) do
        if tok:sub(1, 1) == "/" and #tok > 1 then
            local sw = tok:sub(2):lower()
            if sw == "s" then opt.recursive = true
            elseif sw == "e" then opt.recursive = true; opt.empty = true
            elseif sw == "i" then opt.assumeDir = true
            elseif sw == "q" then opt.quiet = true
            elseif sw == "y" then opt.overwrite = true
            elseif sw == "-y" then opt.overwrite = false
            elseif sw == "f" then opt.full = true
            elseif sw == "h" then opt.hidden = true
            elseif sw == "t" then opt.treeOnly = true end
        else
            pos[#pos + 1] = tok
        end
    end
    if #pos ~= 2 then
        addLine(s, "命令語法不正確。")
        s.errorlevel = 1
        return
    end
    local srcSpec = pos[1]
    local destSpec = pos[2]:gsub("[/\\]+$", "")
    if destSpec == "" then destSpec = fsapi.ROOT_NAME end

    local function isContainer(n)
        return fsapi.isContainer(n)
    end
    local function isVisible(n)
        return opt.hidden or not (n.attr and n.attr.H)
    end
    -- 決定某個子節點是否要納入 xcopy 流程
    local function skipChild(ch)
        if not isVisible(ch) then return true end
        local container = isContainer(ch)
        if not container then
            return opt.treeOnly
        end
        if opt.recursive or opt.treeOnly then
            if not opt.empty and #ch.children == 0 then return true end
            return false
        end
        return true
    end

    local sources, baseDir, pat, exact, rerr = fsapi.resolveTargets(s, srcSpec, { includeHidden = opt.hidden })
    if rerr then
        if rerr == "drive" then addLine(s, "系統找不到指定的磁碟機。") else addLine(s, "找不到檔案 - " .. srcSpec) end
        addLine(s, "已複製 0 個檔案")
        s.errorlevel = 1
        return
    end
    if #sources == 0 then
        addLine(s, "找不到檔案 - " .. srcSpec)
        addLine(s, "已複製 0 個檔案")
        s.errorlevel = 1
        return
    end
    local destNode, derr = resolveNode(s, destSpec)
    local destExisting = destNode ~= nil
    local destParent, destName
    if not destExisting then
        if derr == "drive" then
            addLine(s, "系統找不到指定的磁碟機。")
            addLine(s, "已複製 0 個檔案")
            s.errorlevel = 1
            return
        end
        local pd, pbase = fsapi.splitDirPattern(destSpec)
        if pd == "" then
            destParent = fsapi.currentDir(s)
        else
            destParent = resolveNode(s, pd)
        end
        if not destParent or not fsapi.validNodeName(pbase) then
            addLine(s, "系統找不到指定的路徑。")
            addLine(s, "已複製 0 個檔案")
            s.errorlevel = 1
            return
        end
        destName = pbase
    end

    local jobs = {}
    local hadError = false
    local function schedule(src, parent, name)
        jobs[#jobs + 1] = {
            src = src,
            targetParent = parent,
            targetName = name,
            allowAll = true,
            show = true,
        }
    end
    local function scheduleChildren(src, parent)
        for _, ch in ipairs(src.children) do
            if not skipChild(ch) then
                schedule(ch, parent, ch.name)
            end
        end
    end
    if destExisting then
        if #sources == 1 and not isContainer(sources[1]) and not isContainer(destNode) then
            local src = sources[1]
            if src == destNode then
                addLine(s, "存取被拒。")
                hadError = true
            elseif fsapi.isDescendant(destNode, src) then
                addLine(s, "存取被拒。")
                hadError = true
            elseif destNode.parent then
                -- 單一檔案複製到既有檔案：視為覆寫該目標
                schedule(src, destNode.parent, destNode.name)
            end
        elseif #sources == 1 then
            local src = sources[1]
            if src == destNode or fsapi.isDescendant(destNode, src) then
                addLine(s, "存取被拒。")
                hadError = true
            elseif isContainer(src) then
                scheduleChildren(src, destNode)
            else
                schedule(src, destNode, src.name)
            end
        else
            for _, src in ipairs(sources) do
                if src == destNode or fsapi.isDescendant(destNode, src) then
                    addLine(s, "存取被拒。")
                    hadError = true
                elseif opt.treeOnly and not isContainer(src) then
                    -- /T：只複製目錄結構
                elseif not opt.recursive and isContainer(src) then
                    -- 未加 /S：略過目錄，只複製檔案
                else
                    schedule(src, destNode, src.name)
                end
            end
        end
    else
        -- 目的不存在時一律視為目錄（/I 行為）
        local blocked = false
        for _, src in ipairs(sources) do
            if fsapi.isDescendant(destParent, src) then
                addLine(s, "存取被拒。")
                hadError = true
                blocked = true
            end
        end
        if not blocked then
            local destRoot = fsapi.makeNode(destName, "Folder", destParent)
            if #sources == 1 and isContainer(sources[1]) then
                scheduleChildren(sources[1], destRoot)
            else
                for _, src in ipairs(sources) do
                    if opt.treeOnly and not isContainer(src) then
                        -- /T：只複製目錄結構
                    elseif not opt.recursive and isContainer(src) then
                        -- 未加 /S：略過目錄，只複製檔案
                    else
                        schedule(src, destRoot, src.name)
                    end
                end
            end
        end
    end

    local function currentExisting(job)
        if not job.targetParent or not fsapi.isAttached(job.targetParent) then return nil end
        return job.targetParent.byName[job.targetName:lower()]
    end
    local function ask(job)
        local ex = currentExisting(job)
        if ex and ex ~= job.src and opt.overwrite ~= true and not (ex.attr and ex.attr.R) then
            return "是否要覆寫 " .. ex.path .. " (Yes/No/All)? "
        end
        return nil
    end
    local function exec(job, state)
        local src = job.src
        local ex = currentExisting(job)
        if ex then
            if ex == src then
                addLine(s, "存取被拒。")
                state.errors = state.errors + 1
                return
            end
            if ex.attr and ex.attr.R then
                addLine(s, "存取被拒。")
                state.errors = state.errors + 1
                return
            end
            fsapi.detach(ex)
        end
        local clone = fsapi.cloneSubtree(src, job.targetParent, job.targetName, { maxDepth = 0, maxNodes = 1 })
        if not clone then
            addLine(s, "存取被拒。")
            state.errors = state.errors + 1
            return
        end
        state.ops = state.ops + 1
        local container = isContainer(src)
        if not container then state.files = state.files + 1 end
        local showLine = (not container) or opt.treeOnly
        if showLine and not opt.quiet and job.show then addLine(s, clone.path) end
        if opt.recursive and #src.children > 0 then
            for _, ch in ipairs(src.children) do
                if not skipChild(ch) then
                    jobs[#jobs + 1] = {
                        src = ch,
                        targetParent = clone,
                        targetName = ch.name,
                        allowAll = true,
                        show = true,
                    }
                end
            end
        end
    end
    local function done(state)
        addLine(s, "已複製 " .. formatNumber(state.files) .. " 個檔案")
        s.errorlevel = (state.errors > 0 or hadError or state.ops == 0) and 1 or 0
    end
    runConfirmQueue(s, jobs, ask, exec, done)
end

local function cmdMove(s, args)
    local toks = fsapi.parseArgs(args or "")
    if #toks == 0 then
        addLine(s, "命令語法不正確。")
        s.errorlevel = 1
        return
    end
    if toks[1] == "/?" then
        addLine(s, "MOVE [/Y | /-Y] source [destination]")
        return
    end
    local overwrite = nil
    local pos = {}
    for _, tok in ipairs(toks) do
        if tok:sub(1, 1) == "/" and #tok > 1 then
            local sw = tok:sub(2):lower()
            if sw == "y" then overwrite = true
            elseif sw == "-y" then overwrite = false end
        else
            pos[#pos + 1] = tok
        end
    end
    if #pos < 2 then
        addLine(s, "命令語法不正確。")
        s.errorlevel = 1
        return
    end
    local destSpec = pos[#pos]:gsub("[/\\]+$", "")
    if destSpec == "" then destSpec = fsapi.ROOT_NAME end
    local hadError = false
    local sources = {}
    for i = 1, #pos - 1 do
        local nodes, baseDir, pat, exact, rerr = fsapi.resolveTargets(s, pos[i], { includeHidden = false })
        if rerr then
            if rerr == "drive" then addLine(s, "系統找不到指定的磁碟機。") else addLine(s, "系統找不到指定的檔案。") end
            hadError = true
        elseif #nodes == 0 then
            addLine(s, "系統找不到指定的檔案。")
            hadError = true
        else
            for _, n in ipairs(nodes) do sources[#sources + 1] = n end
        end
    end
    if #sources == 0 then
        s.errorlevel = 1
        return
    end
    local destNode, derr = resolveNode(s, destSpec)
    local destExisting = destNode ~= nil
    local destParent, destName
    if not destExisting then
        if derr == "drive" then
            addLine(s, "系統找不到指定的磁碟機。")
            s.errorlevel = 1
            return
        end
        if #sources > 1 then
            addLine(s, "系統找不到指定的路徑。")
            s.errorlevel = 1
            return
        end
        local pd, pbase = fsapi.splitDirPattern(destSpec)
        if pd == "" then
            destParent = fsapi.currentDir(s)
        else
            destParent = resolveNode(s, pd)
        end
        if not destParent or not fsapi.validNodeName(pbase) then
            addLine(s, "系統找不到指定的路徑。")
            s.errorlevel = 1
            return
        end
        destName = pbase
    end
    local jobs = {}
    for _, src in ipairs(sources) do
        local tp, tname
        if destExisting then
            if src == destNode and not fsapi.isContainer(src) and src.parent then
                -- 檔案移動到自身：視為同目錄同名的無操作
                tp, tname = src.parent, src.name
            elseif src == destNode or fsapi.isDescendant(destNode, src) then
                addLine(s, "存取被拒。")
                hadError = true
            elseif not fsapi.isContainer(src) and not fsapi.isContainer(destNode) and destNode.parent then
                -- 檔案移動到既有檔案：覆寫既有檔案
                tp, tname = destNode.parent, destNode.name
            else
                tp, tname = destNode, src.name
            end
        else
            if fsapi.isDescendant(destParent, src) then
                addLine(s, "存取被拒。")
                hadError = true
            else
                tp, tname = destParent, destName
            end
        end
        if tp then
            local existing = tp.byName[tname:lower()]
            jobs[#jobs + 1] = {
                src = src,
                targetParent = tp,
                targetName = tname,
                existing = existing,
                allowAll = true,
            }
        end
    end
    local function currentExisting(job)
        if not job.targetParent or not fsapi.isAttached(job.targetParent) then return nil end
        return job.targetParent.byName[job.targetName:lower()]
    end
    local function ask(job)
        local ex = currentExisting(job)
        if ex and ex ~= job.src and overwrite ~= true and not (ex.attr and ex.attr.R) then
            return "您要覆寫 " .. fsapi.displayPathFromCwd(s, ex) .. " 嗎? (Yes/No/All): "
        end
        return nil
    end
    local function exec(job, state)
        local src = job.src
        local tp = job.targetParent
        local tname = job.targetName
        local cwdNode = fsapi.currentDir(s)
        local cwdInside = fsapi.isDescendant(cwdNode, src)
        local ex = currentExisting(job)
        if ex and ex ~= src then
            if ex.attr and ex.attr.R then
                addLine(s, "存取被拒。")
                state.errors = state.errors + 1
                return
            end
            fsapi.detach(ex)
        end
        local ok
        if src.parent == tp and src.name:lower() == tname:lower() then
            if src.name ~= tname then ok = fsapi.renameNode(src, tname) else ok = true end
        else
            ok = fsapi.attach(tp, src, tname)
        end
        if not ok then
            addLine(s, "存取被拒。")
            state.errors = state.errors + 1
            return
        end
        if cwdInside then s.cwd = cwdNode.path end
        state.count = state.count + 1
        if fsapi.isContainer(src) then
            state.movedDirs = state.movedDirs + 1
        else
            state.movedFiles = state.movedFiles + 1
        end
    end
    local function done(state)
        if state.movedDirs > 0 then
            addLine(s, "移動了" .. string.format("%10d", state.movedDirs) .. " 個目錄。")
        end
        if state.movedFiles > 0 then
            addLine(s, "移動" .. string.format("%10d", state.movedFiles) .. " 個檔案。")
        end
        s.errorlevel = (state.errors > 0 or hadError or state.count == 0) and 1 or 0
    end
    runConfirmQueue(s, jobs, ask, exec, done)
end

local function cmdRen(s, args)
    local raw = trim(args or "")
    if raw == "/?" then
        addLine(s, "REN [path] oldname newname")
        return
    end
    local pos = fsapi.parseArgs(args or "")
    if #pos ~= 2 then
        addLine(s, "命令語法不正確。")
        s.errorlevel = 1
        return
    end
    local oldSpec, newPat = pos[1], pos[2]
    if newPat:find("[\\/]") then
        addLine(s, "命令語法不正確。")
        s.errorlevel = 1
        return
    end
    local nodes, baseDir, oldPat, exact, rerr, rp = fsapi.resolveTargets(s, oldSpec, { includeHidden = false })
    if rerr then
        if rerr == "drive" then addLine(s, "系統找不到指定的磁碟機。") else addLine(s, "系統找不到指定的檔案。") end
        s.errorlevel = 1
        return
    end
    if #nodes == 0 then
        addLine(s, "系統找不到指定的檔案。")
        s.errorlevel = 1
        return
    end
    local hadError = false
    local function deriveName(src)
        local pat = oldPat
        if not fsapi.hasWildcard(oldSpec) then pat = src.name end
        if newPat:find("*", 1, true) then
            if pat:find("*", 1, true) then
                local prefix, suffix = pat:match("^(.-)%*(.*)$")
                prefix = prefix or ""
                suffix = suffix or ""
                local stem = src.name
                if prefix ~= "" and stem:lower():sub(1, #prefix) == prefix:lower() then
                    stem = stem:sub(#prefix + 1)
                end
                if suffix ~= "" and #stem >= #suffix and stem:lower():sub(-#suffix) == suffix:lower() then
                    stem = stem:sub(1, #stem - #suffix)
                end
                return (newPat:gsub("%*", function() return stem end))
            end
            return (newPat:gsub("%*", function() return src.name end))
        end
        return newPat
    end
    for _, src in ipairs(nodes) do
        if src == fsapi.getRoot() then
            addLine(s, "存取被拒。")
            hadError = true
        else
            local newName = deriveName(src)
            if newName:find("[*?\\/]") or not fsapi.validNodeName(newName) then
                addLine(s, "命令語法不正確。")
                hadError = true
            elseif newName ~= src.name then
                local cwdNode = fsapi.currentDir(s)
                local cwdInside = fsapi.isDescendant(cwdNode, src)
                local ok, reason = fsapi.renameNode(src, newName)
                if not ok then
                    if reason == "exists" then
                        addLine(s, "指定的新檔名已經存在，")
                        addLine(s, "或是找不到檔案。")
                    else
                        addLine(s, "命令語法不正確。")
                    end
                    hadError = true
                elseif cwdInside then
                    s.cwd = cwdNode.path
                end
            end
        end
    end
    s.errorlevel = hadError and 1 or 0
end

local function cmdDel(s, args)
    local toks = fsapi.parseArgs(args or "")
    if #toks == 0 then
        addLine(s, "命令語法不正確。")
        s.errorlevel = 1
        return
    end
    if toks[1] == "/?" then
        addLine(s, "DEL [/P] [/F] [/S] [/Q] [/A[[:]attributes]] names")
        return
    end
    local opt = { prompt = false, force = false, recursive = false, quiet = false, includeHidden = false, filter = nil }
    local pos = {}
    for _, tok in ipairs(toks) do
        if tok:sub(1, 1) == "/" and #tok > 1 then
            local sw = tok:sub(2):lower()
            if sw == "p" then opt.prompt = true
            elseif sw == "f" then opt.force = true
            elseif sw == "s" then opt.recursive = true
            elseif sw == "q" then opt.quiet = true
            elseif sw:sub(1, 1) == "a" then
                opt.includeHidden = true
                local rest = sw:sub(2)
                if rest:sub(1, 1) == ":" then rest = rest:sub(2) end
                if rest ~= "" then opt.filter = rest end
            end
        else
            pos[#pos + 1] = tok
        end
    end
    if #pos == 0 then
        addLine(s, "命令語法不正確。")
        s.errorlevel = 1
        return
    end
    local function attrPass(node)
        if not opt.filter or opt.filter == "" then return true end
        local f = opt.filter
        local i = 1
        while i <= #f do
            local sign = f:sub(i, i)
            local neg = false
            if sign == "+" or sign == "-" then
                neg = (sign == "-")
                i = i + 1
                sign = f:sub(i, i)
            end
            local letter = sign:upper()
            local attr = node.attr or {}
            local has = attr[letter] == true
            if neg then has = not has end
            if not has then return false end
            i = i + 1
        end
        return true
    end
    local jobs = {}
    local hadError = false
    local seen = {}
    for _, spec in ipairs(pos) do
        local wildcard = fsapi.hasWildcard(spec)
        local nodes, baseDir, pat, exact, rerr, rp = fsapi.resolveTargets(s, spec, { recursive = opt.recursive, includeHidden = opt.includeHidden })
        if rerr then
            if rerr == "drive" then addLine(s, "系統找不到指定的磁碟機。") else addLine(s, "找不到 " .. (rp or spec)) end
            hadError = true
        elseif #nodes == 0 then
            local miss = wildcard and (baseDir and (baseDir.path .. "\\" .. pat) or spec) or (rp or spec)
            addLine(s, "找不到 " .. miss)
            hadError = true
        else
            local matched = 0
            for _, n in ipairs(nodes) do
                if attrPass(n) then
                    matched = matched + 1
                    if not seen[n] then
                        seen[n] = true
                        jobs[#jobs + 1] = {
                            node = n,
                            requireConfirm = opt.prompt,
                            allowAll = false,
                            prompt = "刪除 " .. n.path .. " 嗎? (Y/N): ",
                        }
                    end
                end
            end
            if matched == 0 then
                addLine(s, "找不到 " .. spec)
                hadError = true
            end
        end
    end
    local function ask(job)
        if job.requireConfirm then return job.prompt end
        return nil
    end
    local function exec(job, state)
        local node = job.node
        if not fsapi.isAttached(node) then return end
        if node == fsapi.getRoot() then
            addLine(s, "存取被拒。")
            state.errors = state.errors + 1
            return
        end
        if node.attr and node.attr.R and not opt.force then
            addLine(s, node.path)
            addLine(s, "存取被拒。")
            state.errors = state.errors + 1
            return
        end
        if not opt.force and fsapi.isContainer(node) and fsapi.subtreeHasReadOnly(node, true) then
            addLine(s, node.path)
            addLine(s, "存取被拒。")
            state.errors = state.errors + 1
            return
        end
        if opt.force then clearReadOnlyTree(node) end
        removeNodeWithCwdCheck(s, node, state)
    end
    local function done(state)
        s.errorlevel = (hadError or state.errors > 0) and 1 or 0
    end
    runConfirmQueue(s, jobs, ask, exec, done)
end

local function cmdMkdir(s, args)
    local raw = trim(args or "")
    if raw == "/?" then
        addLine(s, "MD [path ...]")
        return
    end
    local toks = fsapi.parseArgs(args or "")
    if #toks == 0 then
        addLine(s, "命令語法不正確。")
        s.errorlevel = 1
        return
    end
    local hadError = false
    for _, spec in ipairs(toks) do
        local clean = spec:gsub("/", "\\")
        if clean == "" then
            addLine(s, "命令語法不正確。")
            hadError = true
        elseif clean:match("^%a:") then
            addLine(s, "系統找不到指定的磁碟機。")
            hadError = true
        else
            local leadingSlash = clean:sub(1, 1) == "\\"
            local rest = clean:gsub("^\\+", "")
            local segs = {}
            for seg in rest:gmatch("[^\\]+") do segs[#segs + 1] = seg end
            local cur = fsapi.currentDir(s)
            local beginIdx = 1
            if leadingSlash then
                cur = fsapi.getRoot()
                if segs[1] and segs[1]:lower() == fsapi.ROOT_NAME then beginIdx = 2 end
            elseif segs[1] and segs[1]:lower() == fsapi.ROOT_NAME then
                cur = fsapi.getRoot()
                beginIdx = 2
            end
            local bad, createdAny, lastSeg = false, false, nil
            for i = beginIdx, #segs do
                local seg = segs[i]
                lastSeg = seg
                if seg == "." then
                    -- stay
                elseif seg == ".." then
                    cur = cur.parent or fsapi.getRoot()
                else
                    local child = cur.byName[seg:lower()]
                    if child then
                        if i < #segs and not fsapi.isContainer(child) then
                            addLine(s, "系統找不到指定的路徑。")
                            hadError = true
                            bad = true
                            break
                        end
                        cur = child
                    else
                        if not fsapi.validNodeName(seg) then
                            addLine(s, "命令語法不正確。")
                            hadError = true
                            bad = true
                            break
                        end
                        cur = fsapi.makeNode(seg, "Folder", cur)
                        createdAny = true
                    end
                end
            end
            if not bad and not createdAny then
                addLine(s, "子目錄或檔案 " .. (lastSeg or spec) .. " 已經存在。")
                hadError = true
            end
        end
    end
    s.errorlevel = hadError and 1 or 0
end

local function cmdRmdir(s, args)
    local toks = fsapi.parseArgs(args or "")
    if #toks == 0 then
        addLine(s, "命令語法不正確。")
        s.errorlevel = 1
        return
    end
    if toks[1] == "/?" then
        addLine(s, "RD [/S [/Q]] [path ...]")
        return
    end
    local recursive, quiet = false, false
    local pos = {}
    for _, tok in ipairs(toks) do
        if tok:sub(1, 1) == "/" and #tok > 1 then
            local sw = tok:sub(2):lower()
            if sw:find("s", 1, true) then recursive = true end
            if sw:find("q", 1, true) then quiet = true end
        else
            pos[#pos + 1] = tok
        end
    end
    if #pos == 0 then
        addLine(s, "命令語法不正確。")
        s.errorlevel = 1
        return
    end
    local jobs = {}
    local hadError = false
    for _, spec in ipairs(pos) do
        local node, err, rp = resolveNode(s, spec)
        if not node then
            if err == "drive" then addLine(s, "系統找不到指定的磁碟機。") else addLine(s, "系統找不到指定的檔案。") end
            hadError = true
        else
            local cur = fsapi.currentDir(s)
            if node == fsapi.getRoot() then
                addLine(s, "存取被拒。")
                hadError = true
            elseif fsapi.isDescendant(cur, node) then
                addLine(s, "程序無法存取檔案，因為檔案正由另一個程序使用。")
                hadError = true
            elseif not fsapi.isContainer(node) then
                addLine(s, "目錄名稱無效。")
                hadError = true
            elseif #node.children > 0 and not recursive then
                addLine(s, "目錄不是空的。")
                hadError = true
            else
                local ro = node.attr and node.attr.R
                if not ro and recursive then
                    ro = fsapi.subtreeHasReadOnly(node, true)
                end
                if ro then
                    addLine(s, "存取被拒。")
                    hadError = true
                else
                    jobs[#jobs + 1] = {
                        node = node,
                        requireConfirm = recursive and not quiet,
                        allowAll = false,
                        prompt = spec .. "，您確定要執行嗎 (Y/N)? ",
                    }
                end
            end
        end
    end
    local function ask(job)
        if job.requireConfirm then return job.prompt end
        return nil
    end
    local function exec(job, state)
        local node = job.node
        if not fsapi.isAttached(node) then return end
        local cur = fsapi.currentDir(s)
        if fsapi.isDescendant(cur, node) then
            addLine(s, "程序無法存取檔案，因為檔案正由另一個程序使用。")
            state.errors = state.errors + 1
            return
        end
        if node.attr and node.attr.R then
            addLine(s, "存取被拒。")
            state.errors = state.errors + 1
            return
        end
        if recursive then
            local ro = fsapi.subtreeHasReadOnly(node, true)
            if ro then
                addLine(s, "存取被拒。")
                state.errors = state.errors + 1
                return
            end
        end
        removeNodeWithCwdCheck(s, node, state)
    end
    local function done(state)
        s.errorlevel = (hadError or state.errors > 0) and 1 or 0
    end
    runConfirmQueue(s, jobs, ask, exec, done)
end

local function cmdAttrib(s, args)
    local raw = trim(args or "")
    if raw == "/?" then
        addLine(s, "ATTRIB [+R | -R] [+A | -A] [+S | -S] [+H | -H] [+I | -I] [+O | -O] [+X | -X] [+P | -P] [+U | -U] [path] [/S [/D]] [/L]")
        return
    end
    local toks = fsapi.parseArgs(args or "")
    local changes = {}
    local hasChange = false
    local recursive = false
    local pos = {}
    local attrSet = {}
    for _, l in ipairs(fsapi.ATTR_LETTERS) do attrSet[l] = true end
    for _, tok in ipairs(toks) do
        local first = tok:sub(1, 1)
        local letter = tok:sub(2, 2):upper()
        if (first == "+" or first == "-") and #tok == 2 and attrSet[letter] then
            changes[letter] = (first == "+")
            hasChange = true
        elseif first == "+" or first == "-" then
            addLine(s, "參數格式不正確 - " .. tok)
            s.errorlevel = 1
            return
        elseif tok:sub(1, 1) == "/" and #tok > 1 then
            local sw = tok:sub(2):lower()
            if sw == "s" then recursive = true end
        else
            pos[#pos + 1] = tok
        end
    end
    local targets = {}
    local seen = {}
    local hadError = false
    local function addTarget(n)
        if not seen[n] then
            seen[n] = true
            targets[#targets + 1] = n
        end
    end
    local function addDescendants(node)
        for _, ch in ipairs(node.children) do
            addTarget(ch)
            addDescendants(ch)
        end
    end
    if #pos == 0 then
        local cur = fsapi.currentDir(s)
        for _, ch in ipairs(cur.children) do
            addTarget(ch)
            if recursive then addDescendants(ch) end
        end
    else
        for _, spec in ipairs(pos) do
            local nodes, baseDir, pat, exact, rerr = fsapi.resolveTargets(s, spec, { recursive = recursive, includeHidden = true })
            if rerr then
                if rerr == "drive" then addLine(s, "系統找不到指定的磁碟機。") else addLine(s, "找不到檔案 - " .. spec) end
                hadError = true
            elseif #nodes == 0 then
                addLine(s, "找不到檔案 - " .. spec)
                hadError = true
            else
                for _, n in ipairs(nodes) do
                    addTarget(n)
                    if recursive and exact then addDescendants(n) end
                end
            end
        end
    end
    for _, n in ipairs(targets) do
        if hasChange then
            for letter, val in pairs(changes) do
                n.attr[letter] = val
            end
        else
            addLine(s, fsapi.formatAttrLine(n))
        end
    end
    s.errorlevel = hadError and 1 or 0
end

local function firstNonOptionTokenIsQuoted(raw)
    local i, n = 1, #raw
    while i <= n do
        while i <= n and raw:sub(i, i):match("%s") do i = i + 1 end
        if i > n then return false end
        local c = raw:sub(i, i)
        if c == "/" then
            while i <= n and not raw:sub(i, i):match("%s") do i = i + 1 end
        else
            return c == '"'
        end
    end
    return false
end

local function cmdFind(s, args)
    local toks = fsapi.parseArgs(args or "")
    if #toks == 0 then
        addLine(s, "FIND: 參數格式不正確")
        s.errorlevel = 1
        return
    end
    if toks[1] == "/?" then
        addLine(s, "FIND [/V] [/C] [/N] [/I] \"string\" [path ...]")
        return
    end
    if not firstNonOptionTokenIsQuoted(args or "") then
        addLine(s, "FIND: 參數格式不正確")
        s.errorlevel = 1
        return
    end
    local flags = {}
    local pattern
    local files = {}
    for _, tok in ipairs(toks) do
        if not pattern and tok:sub(1, 1) == "/" and #tok > 1 then
            local sw = tok:sub(2):lower()
            if sw == "i" then flags.i = true
            elseif sw == "v" then flags.v = true
            elseif sw == "c" then flags.c = true
            elseif sw == "n" then flags.n = true end
        elseif not pattern then
            pattern = tok
        else
            files[#files + 1] = tok
        end
    end
    if not pattern or #files == 0 then
        addLine(s, "FIND: 參數格式不正確")
        s.errorlevel = 1
        return
    end
    local entries = {}
    local nodeCount = 0
    for _, spec in ipairs(files) do
        local nodes, baseDir, pat, exact, rerr = fsapi.resolveTargets(s, spec, { includeHidden = false })
        if rerr then
            entries[#entries + 1] = { missing = spec, drive = (rerr == "drive") }
        elseif #nodes == 0 then
            entries[#entries + 1] = { missing = spec }
        else
            for _, n in ipairs(nodes) do
                entries[#entries + 1] = { node = n }
                nodeCount = nodeCount + 1
            end
        end
    end
    local function emitMissing(spec, drive)
        if drive then
            addLine(s, "系統找不到指定的磁碟機。")
        else
            addLine(s, "找不到檔案 - " .. spec:upper())
        end
    end
    if nodeCount == 0 then
        for _, e in ipairs(entries) do
            if e.missing then emitMissing(e.missing, e.drive) end
        end
        s.errorlevel = 1
        return
    end
    local needle = flags.i and pattern:lower() or pattern
    local totalOut = 0
    local capped = false
    local anyMatch = false
    local sectionCount = 0
    for _, e in ipairs(entries) do
        if capped then break end
        if e.missing then
            emitMissing(e.missing, e.drive)
        else
            local node = e.node
            if totalOut >= MAX_CMD_OUTPUT then capped = true; break end
            sectionCount = sectionCount + 1
            local lines = fsapi.searchLines(node)
            local matched = {}
            for idx, line in ipairs(lines) do
                local hay = flags.i and line:lower() or line
                local hit = hay:find(needle, 1, true) ~= nil
                if flags.v then hit = not hit end
                if hit then matched[#matched + 1] = { idx = idx, text = line } end
            end
            local label = fsapi.displayPathFromCwd(s, node):upper()
            if sectionCount > 1 then addLine(s, "") end
            if flags.c then
                addLine(s, "---------- " .. label .. ": " .. tostring(#matched))
                totalOut = totalOut + 1
            else
                addLine(s, "---------- " .. label)
                for _, m in ipairs(matched) do
                    if totalOut >= MAX_CMD_OUTPUT then capped = true; break end
                    addLine(s, flags.n and ("[" .. tostring(m.idx) .. "]" .. m.text) or m.text)
                    totalOut = totalOut + 1
                end
            end
            if #matched > 0 then anyMatch = true end
        end
    end
    if capped then addLine(s, "... 輸出已達上限，僅顯示部分結果") end
    s.errorlevel = anyMatch and 0 or 1
end

-- FINDSTR 規則運算式：支援 . * + ? ^ $ [class] \x 與 | / \| 交替（Lua pattern 子集）
local function splitRegexAlternatives(pat)
    local parts, cur = {}, {}
    local i, n = 1, #pat
    local inClass = false
    while i <= n do
        local ch = pat:sub(i, i)
        if ch == "\\" and i < n then
            local nxt = pat:sub(i + 1, i + 1)
            if nxt == "|" and not inClass then
                parts[#parts + 1] = table.concat(cur)
                cur = {}
            else
                cur[#cur + 1] = ch .. nxt
            end
            i = i + 2
        elseif ch == "[" and not inClass then
            inClass = true
            cur[#cur + 1] = ch
            i = i + 1
        elseif ch == "]" and inClass then
            inClass = false
            cur[#cur + 1] = ch
            i = i + 1
        elseif ch == "|" and not inClass then
            parts[#parts + 1] = table.concat(cur)
            cur = {}
            i = i + 1
        else
            cur[#cur + 1] = ch
            i = i + 1
        end
    end
    parts[#parts + 1] = table.concat(cur)
    return parts
end

local function regexBranchToLua(branch)
    local out = {}
    local lastAtom = nil
    local i, n = 1, #branch
    local function emit(atom)
        out[#out + 1] = atom
        lastAtom = atom
    end
    local function emitQuotedLit(ch)
        emit((ch:gsub("([%%%^%$%(%)%.%[%]%+%-%*%?|])", "%%%1")))
    end
    while i <= n do
        local ch = branch:sub(i, i)
        if ch == "\\" and i < n then
            local nxt = branch:sub(i + 1, i + 1)
            if nxt == "d" or nxt == "D" or nxt == "w" or nxt == "W" or nxt == "s" or nxt == "S" then
                emit("%" .. nxt)
            elseif nxt == "n" then
                emit("\n")
            elseif nxt == "t" then
                emit("\t")
            elseif nxt == "r" then
                emit("\r")
            elseif nxt == "|" then
                emit("%|")
            else
                emitQuotedLit(nxt)
            end
            i = i + 2
        elseif ch == "[" then
            local j = i + 1
            if branch:sub(j, j) == "^" then j = j + 1 end
            if branch:sub(j, j) == "]" then j = j + 1 end
            while j <= n and branch:sub(j, j) ~= "]" do
                j = j + 1
            end
            local cls = branch:sub(i, j)
            cls = cls:gsub("%%", "%%%%")
            emit(cls)
            i = j + 1
        elseif ch == "." then
            emit(".")
            i = i + 1
        elseif ch == "*" then
            if lastAtom then out[#out + 1] = "*" else emit("%*") end
            i = i + 1
        elseif ch == "+" then
            if lastAtom then
                out[#out + 1] = lastAtom
                out[#out + 1] = "*"
            else
                emit("%+")
            end
            i = i + 1
        elseif ch == "?" then
            if lastAtom then
                out[#out + 1] = lastAtom
                out[#out + 1] = "-"
            else
                emit("%?")
            end
            i = i + 1
        elseif ch == "^" then
            if i == 1 then
                out[#out + 1] = "^"
            else
                emit("%^")
            end
            i = i + 1
        elseif ch == "$" then
            if i == n then
                out[#out + 1] = "$"
            else
                emit("%$")
            end
            i = i + 1
        elseif ch == "%" then
            emit("%%")
            i = i + 1
        else
            emitQuotedLit(ch)
            i = i + 1
        end
    end
    return table.concat(out)
end

local function regexLineFind(line, pat, opt)
    for _, br in ipairs(splitRegexAlternatives(pat)) do
        local p = br
        if (opt.x or opt.b) and p:sub(1, 1) ~= "^" then p = "^" .. p end
        if (opt.x or opt.e) and p:sub(-1) ~= "$" then p = p .. "$" end
        local luaPat = regexBranchToLua(p)
        local ok, res = pcall(string.find, line, luaPat)
        if ok and res ~= nil then return true end
    end
    return false
end

local function cmdFindstr(s, args)
    local toks = fsapi.parseArgs(args or "")
    if #toks == 0 then
        addLine(s, "FINDSTR: 參數格式不正確")
        s.errorlevel = 1
        return
    end
    if toks[1] == "/?" then
        addLine(s, "FINDSTR [/B] [/E] [/L] [/R] [/S] [/I] [/X] [/V] [/N] [/M] [/O] [/P] [/C:string] [strings] [path ...]")
        return
    end
    local opt = { b = false, e = false, l = false, r = false, s = false, i = false, x = false, v = false, n = false, m = false }
    local literalTerms = {}
    local patternToken = nil
    local files = {}
    local filesStarted = false
    local i = 1
    while i <= #toks do
        local tok = toks[i]
        local low = tok:lower()
        if not filesStarted and tok:sub(1, 1) == "/" and #tok > 1 then
            if low:sub(1, 3) == "/c:" then
                local val = tok:sub(4)
                if val == "" and toks[i + 1] then
                    i = i + 1
                    val = toks[i]
                end
                literalTerms[#literalTerms + 1] = val
            elseif low == "/c" and toks[i + 1] then
                i = i + 1
                literalTerms[#literalTerms + 1] = toks[i]
            elseif low == "/off" then
                -- ignore
            elseif low:sub(1, 3) == "/g:" or low == "/g" then
                addLine(s, "FINDSTR: 不支援 /G 選項")
                s.errorlevel = 1
                return
            elseif low:sub(1, 3) == "/a:" then
                -- ignore color
            else
                local sw = tok:sub(2):lower()
                for ci = 1, #sw do
                    local ch = sw:sub(ci, ci)
                    if ch == "b" then opt.b = true
                    elseif ch == "e" then opt.e = true
                    elseif ch == "l" then opt.l = true
                    elseif ch == "r" then opt.r = true
                    elseif ch == "s" then opt.s = true
                    elseif ch == "i" then opt.i = true
                    elseif ch == "x" then opt.x = true
                    elseif ch == "v" then opt.v = true
                    elseif ch == "n" then opt.n = true
                    elseif ch == "m" then opt.m = true
                    elseif ch == "o" or ch == "p" then -- ignore
                    elseif ch == "a" then break
                    end
                end
            end
        elseif patternToken == nil and #literalTerms == 0 and not filesStarted then
            patternToken = tok
        else
            files[#files + 1] = tok
            filesStarted = true
        end
        i = i + 1
    end
    if opt.l and opt.r then
        addLine(s, "只能指定 /L 或 /R。")
        s.errorlevel = 2
        return
    end
    local terms = {}
    if #literalTerms > 0 then
        -- /C: 預設視為字面字串；明確指定 /R 時才以規則運算式解讀
        for _, v in ipairs(literalTerms) do
            if v ~= "" then terms[#terms + 1] = { text = v, literal = not opt.r } end
        end
    elseif patternToken then
        -- FINDSTR 預設即為規則運算式模式，/L 才切換為字面比對
        for word in patternToken:gmatch("%S+") do
            terms[#terms + 1] = { text = word, literal = opt.l }
        end
    end
    if #terms == 0 or #files == 0 then
        addLine(s, "FINDSTR: 參數格式不正確")
        s.errorlevel = 1
        return
    end
    local function lineMatches(line, optTbl, termList)
        local candidate = optTbl.i and line:lower() or line
        for _, term in ipairs(termList) do
            local text = optTbl.i and term.text:lower() or term.text
            local hit
            if term.literal then
                if optTbl.x or (optTbl.b and optTbl.e) then
                    hit = candidate == text
                elseif optTbl.b then
                    hit = candidate:sub(1, #text) == text
                elseif optTbl.e then
                    hit = #candidate >= #text and candidate:sub(-#text) == text
                else
                    hit = candidate:find(text, 1, true) ~= nil
                end
            else
                hit = regexLineFind(candidate, text, optTbl)
            end
            if hit then return true end
        end
        return false
    end
    local entries = {}
    local nodeCount = 0
    local hadWildcard = false
    for _, spec in ipairs(files) do
        local baseDir, pat = fsapi.splitDirPattern(spec)
        if fsapi.hasWildcard(pat) then
            hadWildcard = true
            local nodes, bdir, pp, exact, rerr = fsapi.resolveTargets(s, spec, { recursive = opt.s, includeHidden = false })
            if rerr then
                entries[#entries + 1] = { missing = spec, drive = (rerr == "drive") }
            elseif #nodes == 0 then
                entries[#entries + 1] = { missing = spec }
            else
                for _, n in ipairs(nodes) do
                    entries[#entries + 1] = { node = n }
                    nodeCount = nodeCount + 1
                end
            end
        else
            local node, err = resolveNode(s, spec)
            if not node then
                entries[#entries + 1] = { missing = spec, drive = (err == "drive") }
            elseif opt.s and fsapi.isContainer(node) then
                local function walk(n)
                    entries[#entries + 1] = { node = n }
                    nodeCount = nodeCount + 1
                    for _, ch in ipairs(n.children) do
                        if not (ch.attr and ch.attr.H) then walk(ch) end
                    end
                end
                walk(node)
            else
                entries[#entries + 1] = { node = node }
                nodeCount = nodeCount + 1
            end
        end
    end
    local function emitMissing(spec, drive)
        if drive then
            addLine(s, "系統找不到指定的磁碟機。")
        else
            addLine(s, "FINDSTR: 無法開啟 " .. spec)
        end
    end
    if nodeCount == 0 then
        for _, e in ipairs(entries) do
            if e.missing then emitMissing(e.missing, e.drive) end
        end
        s.errorlevel = 1
        return
    end
    local usePrefix = opt.s or (#files > 1) or hadWildcard
    local cwd = fsapi.currentDir(s)
    local function labelFor(node)
        if fsapi.isDescendant(node, cwd) then
            local rel = fsapi.relPath(node, cwd)
            if rel ~= "." then return rel end
        end
        return node.path
    end
    local totalOut = 0
    local capped = false
    local anyMatch = false
    for _, e in ipairs(entries) do
        if capped then break end
        if e.missing then
            emitMissing(e.missing, e.drive)
        else
            local node = e.node
            if totalOut >= MAX_CMD_OUTPUT then capped = true; break end
            local lines = fsapi.searchLines(node)
            local outLines = {}
            local matchedAny = false
            for idx, line in ipairs(lines) do
                local hit = lineMatches(line, opt, terms)
                if opt.v then hit = not hit end
                if hit then
                    matchedAny = true
                    if opt.m then break end
                    local prefix = ""
                    if usePrefix then prefix = labelFor(node) .. ":" end
                    if opt.n then prefix = prefix .. tostring(idx) .. ":" end
                    outLines[#outLines + 1] = prefix .. line
                end
            end
            if opt.m then
                if matchedAny then
                    addLine(s, labelFor(node))
                    totalOut = totalOut + 1
                    anyMatch = true
                end
            else
                for _, outLine in ipairs(outLines) do
                    if totalOut >= MAX_CMD_OUTPUT then capped = true; break end
                    addLine(s, outLine)
                    totalOut = totalOut + 1
                    anyMatch = true
                end
            end
        end
    end
    if capped then addLine(s, "... 輸出已達上限，僅顯示部分結果") end
    s.errorlevel = anyMatch and 0 or 1
end

local function cmdWhoami(s, args)
    local lp = Players.LocalPlayer
    addLine(s, lp and lp.Name or "")
end

local function cmdChcp(s, args)
    local a = trim(args or "")
    if a == "" then
        if s.codepage == 950 then
            addLine(s, "使用中的字碼頁: " .. tostring(s.codepage))
        else
            addLine(s, "Active code page: " .. tostring(s.codepage))
        end
        return
    end
    local n = tonumber(a)
    if not n then
        addLine(s, "參數格式不正確 - " .. a)
        return
    end
    s.codepage = math.floor(n)
    if s.codepage == 950 then
        addLine(s, "使用中的字碼頁: 950")
    else
        addLine(s, "Active code page: " .. tostring(s.codepage))
    end
end

local function cmdPause(s)
    addLine(s, "請按任意鍵繼續 . . .")
    s.pending = {
        anyKey = true,
        prompt = "",
        handler = function() end,
    }
    invalidateRender()
end

local function cmdExit(s)
    if s.nested > 0 then
        s.nested = s.nested - 1
        return
    end
    closeTabAt(activeIndex)
end

local function cmdCmd(s)
    s.nested = s.nested + 1
    addLines(s, "Roblox Terminal [版本 0.0.1 Beta]\nBy RealZack (maybeisrealzack)\n")
end

local ASSOC_LIST = {
    ".386=vxdfile",
    ".7z=ArchiveFolder",
    ".avi=WMP11.AssocFile.AVI",
    ".bat=batfile",
    ".bmp=Paint.Picture",
    ".cmd=cmdfile",
    ".com=comfile",
    ".doc=Word.Document.8",
    ".docx=Word.Document.12",
    ".exe=exefile",
    ".gif=giffile",
    ".htm=htmlfile",
    ".html=htmlfile",
    ".iso=Windows.IsoFile",
    ".jpeg=jpegfile",
    ".jpg=jpegfile",
    ".js=JSFile",
    ".lnk=lnkfile",
    ".mp3=WMP11.AssocFile.MP3",
    ".mp4=WMP11.AssocFile.MP4",
    ".msi=Msi.Package",
    ".png=pngfile",
    ".ppt=PowerPoint.Show.8",
    ".pptx=PowerPoint.Show.12",
    ".rar=ArchiveFolder",
    ".svg=svgfile",
    ".ttf=ttffile",
    ".txt=txtfilelegacy",
    ".URL=InternetShortcut",
    ".wav=WMP11.AssocFile.WAV",
    ".xls=Excel.Sheet.8",
    ".xlsx=Excel.Sheet.12",
    ".zip=CompressedFolder",
}

local function cmdAssoc(s, args)
    local target = trim(args or "")
    if target == "" then
        for _, line in ipairs(ASSOC_LIST) do addLine(s, line) end
        return
    end
    local key = target:lower()
    for _, line in ipairs(ASSOC_LIST) do
        local ext, progid = line:match("^([^=]+)=(.*)$")
        if ext and ext:lower() == key then
            addLine(s, target .. "=" .. progid)
            return
        end
    end
    addLine(s, "找不到副檔名 " .. target .. " 的檔案關聯")
end

local function cmdCall(s, args)
    local rest = trim(args or "")
    if rest == "" then return end
    if rest:sub(1, 1) == ":" then
        addLine(s, "在批次指令檔之外呼叫批次標籤是不正確的。")
        return
    end
    runCommandLine(s, rest)
end

function runCommandLine(s, rawOriginal)
    local expanded = expandVars(s, rawOriginal)
    local line = trim(expanded)
    if line == "" then return end
    local lowLine = line:lower()
    if lowLine:sub(1, 5) == "echo." or lowLine:sub(1, 5) == "echo:" then
        cmdEcho(s, line:sub(6), true)
        return
    end
    local cmd, rest = line:match("^(%S+)%s*(.*)$")
    if not cmd then return end
    local low = cmd:lower()
    if low == "ver" then cmdVer(s)
    elseif low == "help" then cmdHelp(s, rest)
    elseif low == "cls" then cmdCls(s)
    elseif low == "echo" then cmdEcho(s, rest, false)
    elseif low == "title" then cmdTitle(s, rest, rest)
    elseif low == "color" or low == "colour" then cmdColor(s, rest)
    elseif low == "cd" or low == "chdir" then cmdCd(s, rest, rest)
    elseif low == "dir" then cmdDir(s, rest)
    elseif low == "copy" then cmdCopy(s, rest)
    elseif low == "xcopy" then cmdXcopy(s, rest)
    elseif low == "move" then cmdMove(s, rest)
    elseif low == "ren" or low == "rename" then cmdRen(s, rest)
    elseif low == "del" or low == "erase" then cmdDel(s, rest)
    elseif low == "mkdir" or low == "md" then cmdMkdir(s, rest)
    elseif low == "rd" or low == "rmdir" then cmdRmdir(s, rest)
    elseif low == "attrib" then cmdAttrib(s, rest)
    elseif low == "find" then cmdFind(s, rest)
    elseif low == "findstr" then cmdFindstr(s, rest)
    elseif low == "whoami" then cmdWhoami(s, rest)
    elseif low == "ping" then cmdPing(s)
    elseif low == "date" then cmdDate(s, rest)
    elseif low == "time" then cmdTime(s, rest)
    elseif low == "vol" then cmdVol(s, rest)
    elseif low == "set" then cmdSet(s, rest)
    elseif low == "path" then cmdPath(s, rest)
    elseif low == "prompt" then cmdPrompt(s, rest)
    elseif low == "tasklist" then cmdTasklist(s)
    elseif low == "tree" then cmdTree(s, rest)
    elseif low == "type" then cmdType(s, rest)
    elseif low == "chcp" then cmdChcp(s, rest)
    elseif low == "pause" then cmdPause(s)
    elseif low == "cmd" then cmdCmd(s)
    elseif low == "assoc" then cmdAssoc(s, rest)
    elseif low == "call" then cmdCall(s, rest)
    elseif low == "rem" then
        -- 註解，無輸出
    elseif low == "exit" then cmdExit(s)
    else
        addLine(s, "'" .. cmd .. "' 不是內部或外部命令、可執行的程式或批次檔。")
    end
end
end

--==========================================================================
-- 介面狀態與建立
--==========================================================================
local conns = {}
local function track(conn)
    conns[#conns + 1] = conn
    return conn
end

local alive = true
local suppressSync = false
local terminalFocused = false
local wantFocus = false
local cursorState = { x = 0, y = 0, visible = false }
-- IME 組字狀態：組字期間把 TextBox 移到游標位置並暫時顯示原生 preedit
local ime = {
    composing = false,
    hadWidth = false,
    baseX = 0,
    savedCaret = 0,
    preeditW = 0,
    checking = false,
}
local menuOpen = false
local previewState = nil
local tabs = {}
local resizeHandles = {}
local pool = {}

local vp = (workspace.CurrentCamera and workspace.CurrentCamera.ViewportSize) or Vector2.new(1920, 1009)
local uiScale = math.min(1, vp.X / 1280, vp.Y / 720)
if uiScale <= 0 then uiScale = 1 end
local designW, designH = vp.X / uiScale, vp.Y / uiScale

local win = {
    x = math.floor((designW - WIN_W) / 2),
    y = math.floor((designH - WIN_H) / 2),
    w = WIN_W,
    h = WIN_H,
    state = "normal",
    restoreRect = nil,
    minimized = false,
    closing = false,
    animating = false,
    menuOpen = false,
    settingsOpen = false,
    lastTitleClick = 0,
}

local CMD_ICON_ROWS = {
    "bbbbbbbbbbbbbbbb",
    "bwwwwwwwwwdwdwdb",
    "bttttttttttttttb",
    "b              b",
    "b              b",
    "b  gg    g     b",
    "b g  g g g     b",
    "b g      gg    b",
    "b g  g g  g    b",
    "b  gg     g gg b",
    "b              b",
    "b              b",
    "bbbbbbbbbbbbbbbb",
}
local CMD_ICON_COLORS = {
    b = Color3.fromRGB(143, 146, 151),
    w = Color3.fromRGB(211, 217, 224),
    t = Color3.fromRGB(202, 204, 205),
    d = Color3.fromRGB(104, 121, 145),
    g = Color3.fromRGB(255, 255, 255),
}

local function drawCmdIcon(parent, ox, oy, zIndex)
    frame({
        Parent = parent,
        Position = UDim2.fromOffset(ox, oy),
        Size = UDim2.fromOffset(16, 13),
        BackgroundColor3 = Color3.fromRGB(0, 0, 0),
        BackgroundTransparency = 0,
        ZIndex = zIndex or 5,
    })
    pixelArt(parent, ox, oy, CMD_ICON_ROWS, CMD_ICON_COLORS, zIndex or 5)
end

local ScreenGui = new("ScreenGui", {
    Name = GUI_NAME,
    IgnoreGuiInset = true,
    ResetOnSpawn = false,
    DisplayOrder = 10,
    ZIndexBehavior = Enum.ZIndexBehavior.Sibling,
    Parent = (gethui and gethui()) or game:GetService("CoreGui"),
})

local root = frame({
    Parent = ScreenGui,
    Position = UDim2.fromOffset(0, 0),
    Size = UDim2.fromOffset(designW, designH),
    BackgroundTransparency = 1,
    ClipsDescendants = false,
    ZIndex = 0,
})
new("UIScale", { Parent = root, Scale = uiScale })

-- Aero Snap 預覽
local snapPreview = frame({
    Parent = root,
    Position = UDim2.fromOffset(0, 0),
    Size = UDim2.fromOffset(0, 0),
    BackgroundColor3 = Color3.fromRGB(30, 30, 30),
    BackgroundTransparency = 0.25,
    ZIndex = 2,
    Visible = false,
    Active = false,
}, {
    new("UICorner", { CornerRadius = UDim.new(0, 8) }),
    new("UIStroke", { Color = Color3.fromRGB(110, 110, 110), Thickness = 1, Transparency = 0.2 }),
})

-- 視窗陰影（多層半透明黑影，模擬 Windows 11 陰影）
local shadowLayers = {}
do
    local defs = {
        { grow = 12, yoff = 6, radius = 18, trans = 0.88 },
        { grow = 7, yoff = 4, radius = 14, trans = 0.82 },
        { grow = 3, yoff = 2, radius = 11, trans = 0.72 },
    }
    for _, d in ipairs(defs) do
        local sf = frame({
            Parent = root,
            BackgroundColor3 = Color3.fromRGB(0, 0, 0),
            BackgroundTransparency = d.trans,
            ZIndex = 1,
            Active = false,
        }, {
            new("UICorner", { CornerRadius = UDim.new(0, d.radius) }),
        })
        shadowLayers[#shadowLayers + 1] = { frame = sf, grow = d.grow, yoff = d.yoff }
    end
end

-- 視窗外框（本身透明；底色、邊框與圓角由 windowBg 依實窗量測像素繪製）
local outerFrame = frame({
    Parent = root,
    Position = UDim2.fromOffset(win.x, win.y),
    Size = UDim2.fromOffset(win.w, win.h),
    BackgroundTransparency = 1,
    ClipsDescendants = false,
    ZIndex = 3,
})
local winScale = new("UIScale", { Parent = outerFrame, Scale = 1 })

-- 視窗框架像素層（ZIndex 1，位於標題列與本文區後方）
-- 實窗的 1px 邊框為半透明亮色疊在桌面上的結果；這裡改以擷取到的實際 RGB
-- 逐段繪成不透明像素，並把圓角外側像素留空，讓陰影/背景自然透出。
-- 全部收在 do 區塊內，避免主程式區塊的 local 數量超過 Luau 的 200 個上限。
local layoutWindowChrome, setWindowChromeFade
do
local chromeFadeParts = {}
local function chromePart(props, baseTransparency)
    local base = baseTransparency or 0
    local part = frame(props)
    part.BackgroundTransparency = base
    part.BorderSizePixel = 0
    chromeFadeParts[#chromeFadeParts + 1] = { part = part, base = base }
    return part
end

-- 10×10 圓角矩陣（量自 Windows Terminal 1.25 實窗 1115×628）
-- 外側像素：上方兩角為 7、下方兩角為 14；其餘像素皆為實際輸出的 RGB。
-- 上方圓角緊鄰外側的抗鋸齒像素（TOP_FADE_COLS）其實是邊框色 51
-- 疊在外側 7 上的混合值：alpha = (v-7)/(51-7)；改以半透明邊框色重繪，
-- 避免不透明深灰像素在淺色背景或關閉鈕紅色懸停底上形成黑色台階。
-- TR = 水平鏡射(TL)、BR = 水平鏡射(BL)。
local CORNER_TL = {
    { 7, 7, 7, 7, 14, 28, 38, 46, 51, 51 },
    { 7, 7, 7, 26, 51, 49, 48, 47, 46, 46 },
    { 7, 7, 39, 50, 46, 46, 46, 46, 46, 46 },
    { 7, 26, 50, 46, 46, 46, 46, 46, 46, 46 },
    { 14, 51, 46, 46, 46, 46, 46, 46, 46, 46 },
    { 28, 49, 46, 46, 46, 46, 46, 46, 46, 46 },
    { 38, 48, 46, 46, 46, 46, 46, 46, 46, 46 },
    { 46, 47, 46, 46, 46, 46, 46, 46, 46, 46 },
    { 51, 46, 46, 46, 46, 46, 46, 46, 46, 46 },
    { 51, 46, 46, 46, 46, 46, 46, 46, 46, 46 },
}
local CORNER_BL = {
    { 55, 12, 12, 12, 12, 12, 12, 12, 12, 12 },
    { 55, 12, 12, 12, 12, 12, 12, 12, 12, 12 },
    { 50, 17, 12, 12, 12, 12, 12, 12, 12, 12 },
    { 43, 25, 12, 12, 12, 12, 12, 12, 12, 12 },
    { 34, 34, 12, 12, 12, 12, 12, 12, 12, 12 },
    { 21, 53, 18, 12, 12, 12, 12, 12, 12, 12 },
    { 14, 32, 42, 12, 12, 12, 12, 12, 12, 12 },
    { 14, 13, 43, 42, 18, 12, 12, 12, 12, 12 },
    { 14, 14, 13, 32, 53, 33, 25, 17, 12, 12 },
    { 14, 14, 13, 13, 20, 33, 42, 50, 54, 54 },
}
-- 上方圓角需以 alpha 混合繪製的格子（TL 1-based 欄位；TR 由 flipX 鏡射）
local TOP_FADE_COLS = {
    [1] = { [5] = true, [6] = true, [7] = true, [8] = true },
    [2] = { [4] = true },
    [3] = { [3] = true },
    [4] = { [2] = true },
    [5] = { [1] = true },
    [6] = { [1] = true },
    [7] = { [1] = true },
    [8] = { [1] = true },
}
local function isTopFade(row, col)
    local cols = TOP_FADE_COLS[row]
    return cols ~= nil and cols[col] == true
end

local windowBg = frame({
    Parent = outerFrame,
    Position = UDim2.fromOffset(0, 0),
    Size = UDim2.new(1, 0, 1, 0),
    BackgroundTransparency = 1,
    ZIndex = 1,
    Active = false,
})

-- 邊框與圓角像素層（ZIndex 4，疊在標題列/分頁與本文區之上，
-- 避免分頁遮罩等元素蓋掉 1px 邊框與圓角）
local framePx = frame({
    Parent = outerFrame,
    Position = UDim2.fromOffset(0, 0),
    Size = UDim2.new(1, 0, 1, 0),
    BackgroundTransparency = 1,
    ZIndex = 4,
    Active = false,
})

-- 底色填滿區（浮動視窗時避開 1px 邊框與四角）
local fillTitleTop = chromePart({
    Parent = windowBg,
    Position = UDim2.fromOffset(10, 1),
    Size = UDim2.new(1, -20, 0, 9),
    BackgroundColor3 = Color3.fromRGB(46, 46, 46),
    ZIndex = 1,
})
local fillTitleMid = chromePart({
    Parent = windowBg,
    Position = UDim2.fromOffset(1, 10),
    Size = UDim2.new(1, -2, 0, 30),
    BackgroundColor3 = Color3.fromRGB(46, 46, 46),
    ZIndex = 1,
})
local fillLine = chromePart({
    Parent = windowBg,
    Position = UDim2.fromOffset(1, 40),
    Size = UDim2.new(1, -2, 0, 1),
    BackgroundColor3 = C.line,
    ZIndex = 1,
})
local fillBodyTop = chromePart({
    Parent = windowBg,
    Position = UDim2.fromOffset(1, 41),
    Size = UDim2.new(1, -2, 1, -51),
    BackgroundColor3 = C.bg,
    ZIndex = 1,
})
local fillBodyLow = chromePart({
    Parent = windowBg,
    Position = UDim2.fromOffset(10, 0),
    Size = UDim2.new(1, -20, 0, 9),
    BackgroundColor3 = C.bg,
    ZIndex = 1,
})

-- 1px 邊框線段（量自實窗的垂直/水平漸層）
local segTop = chromePart({ Parent = framePx, Size = UDim2.fromOffset(0, 1), BackgroundColor3 = Color3.fromRGB(51, 51, 51), ZIndex = 1 })
local segLeftA = chromePart({ Parent = framePx, Size = UDim2.fromOffset(1, 8), BackgroundColor3 = Color3.fromRGB(51, 51, 51), ZIndex = 1 })
local segLeftB = chromePart({ Parent = framePx, Size = UDim2.fromOffset(1, 70), BackgroundColor3 = Color3.fromRGB(57, 57, 57), ZIndex = 1 })
local segLeftC = chromePart({ Parent = framePx, Size = UDim2.fromOffset(1, 155), BackgroundColor3 = Color3.fromRGB(56, 56, 56), ZIndex = 1 })
local segLeftD = chromePart({ Parent = framePx, Size = UDim2.fromOffset(1, 0), BackgroundColor3 = Color3.fromRGB(55, 55, 55), ZIndex = 1 })
local segRightA = chromePart({ Parent = framePx, Size = UDim2.fromOffset(1, 8), BackgroundColor3 = Color3.fromRGB(51, 51, 51), ZIndex = 1 })
local segRightB = chromePart({ Parent = framePx, Size = UDim2.fromOffset(1, 56), BackgroundColor3 = Color3.fromRGB(57, 57, 57), ZIndex = 1 })
local segRightC = chromePart({ Parent = framePx, Size = UDim2.fromOffset(1, 169), BackgroundColor3 = Color3.fromRGB(56, 56, 56), ZIndex = 1 })
local segRightD = chromePart({ Parent = framePx, Size = UDim2.fromOffset(1, 0), BackgroundColor3 = Color3.fromRGB(55, 55, 55), ZIndex = 1 })
local segBottomA = chromePart({ Parent = framePx, Size = UDim2.fromOffset(0, 1), BackgroundColor3 = Color3.fromRGB(54, 54, 54), ZIndex = 1 })
local segBottomB = chromePart({ Parent = framePx, Size = UDim2.fromOffset(0, 1), BackgroundColor3 = Color3.fromRGB(53, 53, 53), ZIndex = 1 })
local segBottomC = chromePart({ Parent = framePx, Size = UDim2.fromOffset(0, 1), BackgroundColor3 = Color3.fromRGB(52, 52, 52), ZIndex = 1 })
local segBottomD = chromePart({ Parent = framePx, Size = UDim2.fromOffset(0, 1), BackgroundColor3 = Color3.fromRGB(53, 53, 53), ZIndex = 1 })
local segBottomE = chromePart({ Parent = framePx, Size = UDim2.fromOffset(0, 1), BackgroundColor3 = Color3.fromRGB(54, 54, 54), ZIndex = 1 })

-- 圓角像素塊：同一列相同顏色合併成一個長條，減少實例數；
-- 上方圓角的抗鋸齒格改為 1×1 半透明邊框色（RGB 51、透明度 1-(v-7)/44）
local function buildCornerBlock(matrix, outsideValue, flipX)
    local block = frame({
        Parent = framePx,
        Size = UDim2.fromOffset(10, 10),
        BackgroundTransparency = 1,
        ZIndex = 1,
        Active = false,
    })
    local fadeTop = outsideValue == 7
    for row = 1, 10 do
        local values = matrix[row]
        local col = 1
        while col <= 10 do
            local v = values[col]
            if v == outsideValue then
                col = col + 1
            elseif fadeTop and isTopFade(row, col) then
                local x = flipX and (10 - col) or (col - 1)
                chromePart({
                    Parent = block,
                    Position = UDim2.fromOffset(x, row - 1),
                    Size = UDim2.fromOffset(1, 1),
                    BackgroundColor3 = Color3.fromRGB(51, 51, 51),
                    ZIndex = 1,
                }, 1 - (v - 7) / 44)
                col = col + 1
            else
                local startCol = col
                while col <= 10 and values[col] == v and not (fadeTop and isTopFade(row, col)) do
                    col = col + 1
                end
                local x = flipX and (11 - col) or (startCol - 1)
                chromePart({
                    Parent = block,
                    Position = UDim2.fromOffset(x, row - 1),
                    Size = UDim2.fromOffset(col - startCol, 1),
                    BackgroundColor3 = Color3.fromRGB(v, v, v),
                    ZIndex = 1,
                })
            end
        end
    end
    return block
end

-- 底部圓角拆成底色層與弧線層：
-- · 底色層位於 windowBg（本文區與捲軸之下），只填內部像素 RGB(12)；
--   原本的底部角塊在 framePx（本文區之上）會蓋住捲軸，拆層後捲軸可正常顯示。
-- · 弧線層留在 framePx（最上層），只畫圓角弧線與抗鋸齒像素（12 / 14 略過）。
local function buildBottomCornerBg(matrix, flipX)
    local block = frame({
        Parent = windowBg,
        Size = UDim2.fromOffset(10, 10),
        BackgroundTransparency = 1,
        ZIndex = 1,
        Active = false,
    })
    for row = 1, 10 do
        local values = matrix[row]
        local col = 1
        while col <= 10 do
            local v = values[col]
            if v == 12 then
                local startCol = col
                while col <= 10 and values[col] == 12 do
                    col = col + 1
                end
                local x = flipX and (11 - col) or (startCol - 1)
                chromePart({
                    Parent = block,
                    Position = UDim2.fromOffset(x, row - 1),
                    Size = UDim2.fromOffset(col - startCol, 1),
                    BackgroundColor3 = C.bg,
                    ZIndex = 1,
                })
            else
                col = col + 1
            end
        end
    end
    return block
end

local function buildBottomCornerArc(matrix, flipX)
    local block = frame({
        Parent = framePx,
        Size = UDim2.fromOffset(10, 10),
        BackgroundTransparency = 1,
        ZIndex = 1,
        Active = false,
    })
    for row = 1, 10 do
        local values = matrix[row]
        local col = 1
        while col <= 10 do
            local v = values[col]
            if v == 12 or v == 14 then
                col = col + 1
            elseif v == 13 then
                -- 外緣過渡格：以半透明底色疊在外側
                local x = flipX and (10 - col) or (col - 1)
                chromePart({
                    Parent = block,
                    Position = UDim2.fromOffset(x, row - 1),
                    Size = UDim2.fromOffset(1, 1),
                    BackgroundColor3 = C.bg,
                    ZIndex = 1,
                }, 0.5)
                col = col + 1
            else
                local startCol = col
                while col <= 10 and values[col] == v do
                    col = col + 1
                end
                local x = flipX and (11 - col) or (startCol - 1)
                local alpha = math.clamp((v - 14) / 41, 0, 1)
                chromePart({
                    Parent = block,
                    Position = UDim2.fromOffset(x, row - 1),
                    Size = UDim2.fromOffset(col - startCol, 1),
                    BackgroundColor3 = Color3.fromRGB(55, 55, 55),
                    ZIndex = 1,
                }, 1 - alpha)
            end
        end
    end
    return block
end

local cornerTL = buildCornerBlock(CORNER_TL, 7, false)
local cornerTR = buildCornerBlock(CORNER_TL, 7, true)
local cornerBgBL = buildBottomCornerBg(CORNER_BL, false)
local cornerBgBR = buildBottomCornerBg(CORNER_BL, true)
local cornerBL = buildBottomCornerArc(CORNER_BL, false)
local cornerBR = buildBottomCornerArc(CORNER_BL, true)

-- 關閉鈕懸停/按下時，右上圓角內側（按鈕涵蓋的鏡射欄 0..8）改由按鈕紅填滿，
-- 消除原本覆蓋在紅色上的深灰標題列缺角；弧線外側留空格與弧線 alpha 格
-- 仍由 cornerTR 繪製（後者自然疊在紅色按鈕底上），邊框色 51 的格維持不變。
-- 內側 47..50 的漸層格依 beta=(v-46)/5 與紅色混合（保留邊框弧線的柔邊）。
local closeCornerParts = {}
local closeCornerOverlay = frame({
    Parent = framePx,
    Position = UDim2.fromOffset(0, 0),
    Size = UDim2.fromOffset(10, 10),
    BackgroundTransparency = 1,
    Visible = false,
    ZIndex = 2,
    Active = false,
})
for row = 0, 9 do
    local tlRow = row + 1
    local values = CORNER_TL[tlRow]
    local col = 0
    while col <= 8 do
        local tlCol = 10 - col
        local v = values[tlCol]
        if v == 7 or v == 51 or isTopFade(tlRow, tlCol) then
            col = col + 1
        elseif v >= 46 then
            local startCol = col
            local beta = (v - 46) / 5
            while col <= 8 and values[10 - col] == v do
                col = col + 1
            end
            local part = chromePart({
                Parent = closeCornerOverlay,
                Position = UDim2.fromOffset(startCol, row),
                Size = UDim2.fromOffset(col - startCol, 1),
                BackgroundColor3 = C.closeHover,
                ZIndex = 1,
            })
            closeCornerParts[#closeCornerParts + 1] = { part = part, beta = beta }
        else
            col = col + 1
        end
    end
end
win.closeCornerState = "none"
function win.syncCloseCorner(maximized)
    if maximized or win.closeCornerState == "none" then
        closeCornerOverlay.Visible = false
        return
    end
    local red = (win.closeCornerState == "press") and C.closePress or C.closeHover
    for _, entry in ipairs(closeCornerParts) do
        local beta = entry.beta
        local rest = 1 - beta
        entry.part.BackgroundColor3 = Color3.new(
            0.2 * beta + red.R * rest,
            0.2 * beta + red.G * rest,
            0.2 * beta + red.B * rest
        )
    end
    closeCornerOverlay.Visible = true
end
function win.setCloseCorner(state)
    win.closeCornerState = state or "none"
    win.syncCloseCorner(win.state == "maximized")
end

-- 依視窗尺寸與狀態排列框架像素；最大化時為無邊框、直角、填滿整個視窗
function layoutWindowChrome()
    local w = math.max(1, win.w)
    local h = math.max(1, win.h)
    local maximized = win.state == "maximized"
    -- 通知關閉鈕同步底色裁切（浮動時沿圓角切、最大化時完整矩形）
    if win.syncCaptionCorner then
        win.syncCaptionCorner(maximized)
    end
    -- 同步右上圓角關閉鈕懸停覆蓋層（最大化時隱藏）
    if win.syncCloseCorner then
        win.syncCloseCorner(maximized)
    end
    if maximized then
        fillTitleTop.Visible = true
        fillTitleTop.Position = UDim2.fromOffset(0, 0)
        fillTitleTop.Size = UDim2.fromOffset(w, 40)
        fillLine.Visible = true
        fillLine.Position = UDim2.fromOffset(0, 40)
        fillLine.Size = UDim2.fromOffset(w, 1)
        fillBodyTop.Visible = true
        fillBodyTop.Position = UDim2.fromOffset(0, 41)
        fillBodyTop.Size = UDim2.fromOffset(w, math.max(0, h - 41))
        fillTitleMid.Visible = false
        fillBodyLow.Visible = false
        cornerTL.Visible = false
        cornerTR.Visible = false
        cornerBL.Visible = false
        cornerBR.Visible = false
        cornerBgBL.Visible = false
        cornerBgBR.Visible = false
        segTop.Visible = false
        segLeftA.Visible = false
        segLeftB.Visible = false
        segLeftC.Visible = false
        segLeftD.Visible = false
        segRightA.Visible = false
        segRightB.Visible = false
        segRightC.Visible = false
        segRightD.Visible = false
        segBottomA.Visible = false
        segBottomB.Visible = false
        segBottomC.Visible = false
        segBottomD.Visible = false
        segBottomE.Visible = false
        return
    end

    fillTitleTop.Visible = true
    fillTitleTop.Position = UDim2.fromOffset(10, 1)
    fillTitleTop.Size = UDim2.fromOffset(math.max(0, w - 20), 9)
    fillTitleMid.Visible = true
    fillTitleMid.Position = UDim2.fromOffset(1, 10)
    fillTitleMid.Size = UDim2.fromOffset(math.max(0, w - 2), 30)
    fillLine.Visible = true
    fillLine.Position = UDim2.fromOffset(1, 40)
    fillLine.Size = UDim2.fromOffset(math.max(0, w - 2), 1)
    fillBodyTop.Visible = true
    fillBodyTop.Position = UDim2.fromOffset(1, 41)
    fillBodyTop.Size = UDim2.fromOffset(math.max(0, w - 2), math.max(0, h - 51))
    fillBodyLow.Visible = true
    fillBodyLow.Position = UDim2.fromOffset(10, h - 10)
    fillBodyLow.Size = UDim2.fromOffset(math.max(0, w - 20), 9)

    cornerTL.Visible = true
    cornerTL.Position = UDim2.fromOffset(0, 0)
    cornerTR.Visible = true
    cornerTR.Position = UDim2.fromOffset(w - 10, 0)
    closeCornerOverlay.Position = UDim2.fromOffset(w - 10, 0)
    cornerBL.Visible = true
    cornerBL.Position = UDim2.fromOffset(0, h - 10)
    cornerBR.Visible = true
    cornerBR.Position = UDim2.fromOffset(w - 10, h - 10)
    cornerBgBL.Visible = true
    cornerBgBL.Position = UDim2.fromOffset(0, h - 10)
    cornerBgBR.Visible = true
    cornerBgBR.Position = UDim2.fromOffset(w - 10, h - 10)

    local function setSeg(seg, x, y, sw, sh)
        sw = math.max(0, sw)
        sh = math.max(0, sh)
        seg.Visible = sw > 0 and sh > 0
        seg.Position = UDim2.fromOffset(x, y)
        seg.Size = UDim2.fromOffset(sw, sh)
    end
    setSeg(segTop, 10, 0, w - 20, 1)
    -- 左邊框：y=10..17 51、18..87 57、88..242 56、243..h-11 55
    setSeg(segLeftA, 0, 10, 1, 8)
    setSeg(segLeftB, 0, 18, 1, 70)
    setSeg(segLeftC, 0, 88, 1, 155)
    setSeg(segLeftD, 0, 243, 1, h - 253)
    -- 右邊框：y=10..17 51、18..73 57、74..242 56、243..h-11 55
    setSeg(segRightA, w - 1, 10, 1, 8)
    setSeg(segRightB, w - 1, 18, 1, 56)
    setSeg(segRightC, w - 1, 74, 1, 169)
    setSeg(segRightD, w - 1, 243, 1, h - 253)
    -- 下邊框：54 / 53 / 52 / 53 / 54 五段；窄視窗時依比例縮放
    local S = math.max(0, w - 20)
    local a = math.floor(S * 38 / 1095)
    local b = math.floor(S * 306 / 1095)
    local c = math.max(0, S - 2 * a - 2 * b)
    local by = h - 1
    setSeg(segBottomA, 10, by, a, 1)
    setSeg(segBottomB, 10 + a, by, b, 1)
    setSeg(segBottomC, 10 + a + b, by, c, 1)
    setSeg(segBottomD, 10 + a + b + c, by, b, 1)
    setSeg(segBottomE, 10 + a + 2 * b + c, by, a, 1)
end

-- 開關窗動畫：統一切換所有框架像素的透明度（保留各像素原本的基底透明度）
function setWindowChromeFade(t)
    t = math.clamp(t, 0, 1)
    for _, entry in ipairs(chromeFadeParts) do
        entry.part.BackgroundTransparency = t + (1 - t) * entry.base
    end
end
end

local titlebar = frame({
    Parent = outerFrame,
    Position = UDim2.fromOffset(0, 0),
    Size = UDim2.new(1, 0, 0, TITLEBAR_H),
    BackgroundTransparency = 1,
    ClipsDescendants = false,
    ZIndex = 2,
    Active = true,
})
local tabLayer = frame({
    Parent = titlebar,
    Position = UDim2.fromOffset(0, 0),
    Size = UDim2.new(1, 1),
    BackgroundTransparency = 1,
    ZIndex = 2,
    Active = false,
})

-- 未使用分頁的滑鼠停留底色（內縮圓角矩形）。
-- 置於 tabLayer 直屬層級、ZIndex 高於所有分頁本體（Z3），
-- 避免被相鄰使用中分頁的底部弧線遮罩（位於分頁本體內）蓋住。
local tabHoverPill = frame({
    Parent = tabLayer,
    Position = UDim2.fromOffset(12, 13),
    Size = UDim2.fromOffset(232, 24),
    BackgroundColor3 = C.tabHoverInactive,
    BackgroundTransparency = 0,
    Visible = false,
    ZIndex = 5,
    Active = false,
}, { new("UICorner", { CornerRadius = UDim.new(0, 4) }) })
local hoverPillOwner = nil

-- 分頁列：新增分頁按鈕（11×11 的 + 字形，像素分佈量自 Windows Terminal 1.25 實窗）
local plusBtn = button({
    Parent = titlebar,
    Position = UDim2.fromOffset(253, 8),
    Size = UDim2.fromOffset(32, 32),
    BackgroundTransparency = 1,
    ZIndex = 4,
    Active = true,
})
do
    local plusMain = Color3.fromRGB(225, 225, 225)
    local plusCapTop = Color3.fromRGB(117, 117, 117)
    local plusCapBot = Color3.fromRGB(166, 166, 166)
    local function plusPx(px, py, w, h, col, zIndex)
        frame({
            Parent = plusBtn,
            Position = UDim2.fromOffset(px, py),
            Size = UDim2.fromOffset(w, h),
            BackgroundColor3 = col,
            BackgroundTransparency = 0,
            ZIndex = zIndex or 5,
        })
    end
    plusPx(12, 16, 9, 1, plusMain)
    plusPx(16, 12, 1, 9, plusMain)
    plusPx(11, 16, 1, 1, plusCapTop)
    plusPx(21, 16, 1, 1, plusCapBot)
    plusPx(16, 11, 1, 1, plusCapTop)
    plusPx(16, 21, 1, 1, plusCapBot)
    plusPx(16, 16, 1, 1, Color3.fromRGB(247, 247, 247), 6)
end

local sepFrame = frame({
    Parent = titlebar,
    Position = UDim2.fromOffset(285, 13),
    Size = UDim2.fromOffset(1, 24),
    BackgroundColor3 = C.sep,
    BackgroundTransparency = 0,
    ZIndex = 3,
    Active = false,
})

-- 分頁列尾端（+ / 分隔線 / 下拉鈕）下方的底線色略深（實窗為 #252525）
local footerLine = frame({
    Parent = titlebar,
    Position = UDim2.fromOffset(249, TITLEBAR_H),
    Size = UDim2.fromOffset(68, 1),
    BackgroundColor3 = Color3.fromRGB(37, 37, 37),
    BackgroundTransparency = 0,
    ZIndex = 1,
    Active = false,
})

local chevronBtn = button({
    Parent = titlebar,
    Position = UDim2.fromOffset(286, 8),
    Size = UDim2.fromOffset(28, 32),
    BackgroundTransparency = 1,
    ZIndex = 4,
    Active = true,
})
do
    local chevronIcon = frame({ Parent = chevronBtn, Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1, ZIndex = 4, Active = false })
    -- 下拉箭頭：8×6 的反鋸齒像素分佈（量自 Windows Terminal 1.25 實窗）
    pixelArt(chevronIcon, 10, 14, {
        "A......A",
        "BC....CB",
        "ADC..CDA",
        ".ADCCDA.",
        "..ADDA..",
        "...EE...",
    }, {
        A = Color3.fromRGB(66, 66, 66),
        B = Color3.fromRGB(209, 209, 209),
        C = Color3.fromRGB(138, 138, 138),
        D = Color3.fromRGB(222, 222, 222),
        E = Color3.fromRGB(56, 56, 56),
    }, 5)
end

-- 右上角視窗控制按鈕
-- 圖示為實窗擷取的像素矩陣（標題列底色 46；亮度 v 代表白色覆蓋率 (v-46)/209）
local minBtnInfo, maxBtnInfo, closeBtnInfo
do
local TITLE_BG_R = 46
local function captionCells(parent, ox, oy, rows, zIndex)
    for r = 1, #rows do
        local row = rows[r]
        for c = 1, #row do
            local v = row[c]
            if v > TITLE_BG_R then
                -- 117 經引擎量化會掉成 116，補 0.25 個亮度階使其精確落在 117；
                -- 其餘值（191/232/239/255）不加偏差，避免 232 被推成 233。
                local bias = (v == 117) and 0.25 or 0
                local alpha = math.clamp((v - TITLE_BG_R + bias) / (255 - TITLE_BG_R), 0, 1)
                frame({
                    Parent = parent,
                    Position = UDim2.fromOffset(ox + c - 1, oy + r - 1),
                    Size = UDim2.fromOffset(1, 1),
                    BackgroundColor3 = Color3.fromRGB(255, 255, 255),
                    BackgroundTransparency = 1 - alpha,
                    ZIndex = zIndex or 7,
                    Active = false,
                })
            end
        end
    end
end

-- 最小化：10×1（按鈕內 x=18..27、y=20）
local MIN_ROWS = {
    { 239, 255, 255, 255, 255, 255, 255, 255, 255, 239 },
}
-- 最大化：10×10（按鈕內 x=18..27、y=16..25）
local MAX_ROWS = {
    { 191, 255, 255, 255, 255, 255, 255, 255, 255, 191 },
    { 255, 71, 0, 0, 0, 0, 0, 0, 71, 255 },
    { 255, 0, 0, 0, 0, 0, 0, 0, 0, 255 },
    { 255, 0, 0, 0, 0, 0, 0, 0, 0, 255 },
    { 255, 0, 0, 0, 0, 0, 0, 0, 0, 255 },
    { 255, 0, 0, 0, 0, 0, 0, 0, 0, 255 },
    { 255, 0, 0, 0, 0, 0, 0, 0, 0, 255 },
    { 255, 0, 0, 0, 0, 0, 0, 0, 0, 255 },
    { 255, 71, 0, 0, 0, 0, 0, 0, 71, 255 },
    { 191, 255, 255, 255, 255, 255, 255, 255, 255, 191 },
}
-- 關閉：10×10（按鈕內 x=18..27、y=16..25）
local CLOSE_ROWS = {
    { 232, 117, 0, 0, 0, 0, 0, 0, 117, 232 },
    { 117, 239, 117, 0, 0, 0, 0, 117, 239, 117 },
    { 0, 117, 239, 117, 0, 0, 117, 239, 117, 0 },
    { 0, 0, 117, 239, 117, 117, 239, 117, 0, 0 },
    { 0, 0, 0, 117, 239, 239, 117, 0, 0, 0 },
    { 0, 0, 0, 117, 239, 239, 117, 0, 0, 0 },
    { 0, 0, 117, 239, 117, 117, 239, 117, 0, 0 },
    { 0, 117, 239, 117, 0, 0, 117, 239, 117, 0 },
    { 117, 239, 117, 0, 0, 0, 0, 117, 239, 117 },
    { 232, 117, 0, 0, 0, 0, 0, 0, 117, 232 },
}
-- 還原（最大化狀態）：10×10（按鈕內 x=18..27、y=16..25）
-- 依 Segoe Fluent Icons U+E923 於 10px 的點陣幾何：左下完整 8×8 方框（欄 1..8、列 3..10），
-- 右上方後框只露上緣（欄 3..9、列 1）與右緣（欄 10、列 2..8），轉角沿用實測圖示的 191/71 系數
local RESTORE_ROWS = {
    { 0, 0, 191, 255, 255, 255, 255, 255, 191, 0 },
    { 0, 0, 0, 0, 0, 0, 0, 0, 208, 191 },
    { 191, 255, 255, 255, 255, 255, 255, 191, 0, 255 },
    { 255, 71, 0, 0, 0, 0, 71, 255, 0, 255 },
    { 255, 0, 0, 0, 0, 0, 0, 255, 0, 255 },
    { 255, 0, 0, 0, 0, 0, 0, 255, 0, 255 },
    { 255, 0, 0, 0, 0, 0, 0, 255, 0, 255 },
    { 255, 0, 0, 0, 0, 0, 0, 255, 0, 191 },
    { 255, 71, 0, 0, 0, 0, 71, 255, 0, 0 },
    { 191, 255, 255, 255, 255, 255, 255, 191, 0, 0 },
}

local captionButtons = {}
local function makeCaptionButton(offsetRight, kind)
    local btn = button({
        Parent = titlebar,
        Position = UDim2.new(1, offsetRight, 0, 0),
        Size = UDim2.fromOffset(46, 40),
        BackgroundColor3 = C.titlebar,
        BackgroundTransparency = 1,
        ZIndex = 6,
        Active = true,
    })
    local iconLayer = frame({ Parent = btn, Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1, ZIndex = 6, Active = false })
    local info = { btn = btn, kind = kind, iconLayer = iconLayer }
    if kind == "min" then
        captionCells(iconLayer, 18, 20, MIN_ROWS, 7)
    elseif kind == "max" then
        info.normalIcon = frame({ Parent = iconLayer, Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1, ZIndex = 7, Active = false })
        captionCells(info.normalIcon, 18, 16, MAX_ROWS, 7)
        info.restoreIcon = frame({ Parent = iconLayer, Size = UDim2.new(1, 0, 1, 0), BackgroundTransparency = 1, ZIndex = 7, Visible = false, Active = false })
        captionCells(info.restoreIcon, 18, 16, RESTORE_ROWS, 7)
    elseif kind == "close" then
        captionCells(iconLayer, 18, 16, CLOSE_ROWS, 7)
        -- 關閉鈕底色改由子圖層分段繪製：浮動視窗時依右上圓角裁切，
        -- 避免底色填進圓角外側留空像素而滲出圓角（紅色三角形外露）；
        -- 最大化（直角、無圓角）時改顯示完整 46×40 矩形。
        local bgLayer = frame({ Parent = btn, Size = UDim2.fromOffset(46, 40), BackgroundTransparency = 1, ZIndex = 5, Active = false })
        local bgParts = {}
        local clipParts = {}
        local function bgRect(ox, oy, sw, sh)
            local part = frame({
                Parent = bgLayer,
                Position = UDim2.fromOffset(ox, oy),
                Size = UDim2.fromOffset(sw, sh),
                BackgroundColor3 = C.closeHover,
                BackgroundTransparency = 1,
                ZIndex = 5,
                Active = false,
            })
            bgParts[#bgParts + 1] = part
            return part
        end
        -- 圓角區以外的部分：左側 37×40、右下 9×30
        clipParts[#clipParts + 1] = bgRect(0, 0, 37, 40)
        clipParts[#clipParts + 1] = bgRect(37, 10, 9, 30)
        -- 與 10×10 右上圓角重疊的 9 欄（按鈕內 x=37..45）逐列裁切：
        -- 對應 CORNER_TL 鏡射後值為 7 的留空像素（y=0 缺 x=43..45、y=1 缺 x=44..45、y=2 缺 x=45）
        clipParts[#clipParts + 1] = bgRect(37, 0, 6, 1)
        clipParts[#clipParts + 1] = bgRect(37, 1, 7, 1)
        clipParts[#clipParts + 1] = bgRect(37, 2, 8, 1)
        clipParts[#clipParts + 1] = bgRect(37, 3, 9, 37)
        local fullPart = bgRect(0, 0, 46, 40)
        fullPart.Visible = false
        info.bgParts = bgParts
        win.syncCaptionCorner = function(maximized)
            fullPart.Visible = maximized
            for _, p in ipairs(clipParts) do
                p.Visible = not maximized
            end
        end
    end
    captionButtons[kind] = info
    return info
end

minBtnInfo = makeCaptionButton(-139, "min")
maxBtnInfo = makeCaptionButton(-93, "max")
closeBtnInfo = makeCaptionButton(-47, "close")
end

-- 終端機本文區（底色由 windowBg 繪製，本文區本身透明）
local body = frame({
    Parent = outerFrame,
    Position = UDim2.fromOffset(0, BODY_TOP),
    Size = UDim2.new(1, 0, 1, -BODY_TOP),
    BackgroundTransparency = 1,
    ClipsDescendants = true,
    ZIndex = 3,
    Active = false,
})
local cursorStroke = new("UIStroke", {
    Color = C.cursor,
    Thickness = 1,
    Enabled = false,
    ApplyStrokeMode = Enum.ApplyStrokeMode.Border,
})
local cursorFrame = frame({
    Parent = body,
    Position = UDim2.fromOffset(PAD_L, PAD_T),
    Size = UDim2.fromOffset(1, ROW_H),
    BackgroundColor3 = C.cursor,
    BackgroundTransparency = 0,
    ZIndex = 10,
    Visible = false,
}, { cursorStroke })

local textBox = new("TextBox", {
    Parent = body,
    Position = UDim2.fromOffset(PAD_L, PAD_T),
    Size = UDim2.new(1, -PAD_L - PAD_R, 1, -PAD_T - PAD_B),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    Text = "",
    PlaceholderText = "",
    TextTransparency = 1,
    TextColor3 = C.bg,
    TextSize = 1,
    Font = Enum.Font.Code,
    MultiLine = false,
    TextEditable = true,
    ClearTextOnFocus = false,
    TextWrapped = false,
    ClipsDescendants = true,
    ZIndex = 20,
    Active = true,
})

-- 固定隱藏樣式的量測用 TextLabel：TextSize=1 時量到的寬度穩定且與主 TextBox 一致，
-- 用來當作 IME preedit 偵測的基準寬度（主 TextBox 在組字結束還原樣式時會瞬時抖動）
ime.probe = new("TextLabel", {
    Name = "ImeProbe",
    Parent = body,
    Position = UDim2.fromOffset(-10, -10),
    Size = UDim2.fromOffset(10, 10),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    Text = "",
    TextTransparency = 1,
    TextColor3 = C.bg,
    TextSize = 1,
    Font = Enum.Font.Code,
    TextXAlignment = Enum.TextXAlignment.Center,
    TextYAlignment = Enum.TextYAlignment.Center,
    TextWrapped = false,
    ZIndex = 1,
    Active = false,
    Visible = true,
})

-- 下拉功能表（WinUI 3 MenuFlyout + 壓克力材質）
-- 版面依實機截圖量測（419×314、5 個設定檔）：表面 405×271、列節距 33px、
-- 圖示 16×16 位於表面 x=15..30、標題墨跡起於 x=44、快捷鍵欄靠左對齊且右緣內縮 16；
-- 表面為 RGB44.5 不透明雜訊（42..47、σ≈1.05），無邊框、無反光、無底部暗角。
-- 本複刻僅保留「命令提示字元」一個設定檔，換算後表面 230×139：
-- 列 y=4/40/73/106、高 29、x=4 寬 222；分隔線 y=36；快捷鍵欄 x=149 寬 66。
local MENU_W, MENU_H = 230, 139
-- CanvasGroup 會把子物件裁切在自己的矩形內，因此四周各留 MENU_PAD 的透明邊界容納陰影；
-- 表面本體位於 (MENU_PAD, MENU_PAD)，對外錨點仍為表面左上角。
local MENU_PAD = 14
local menuCanvas = new("CanvasGroup", {
    Parent = outerFrame,
    Position = UDim2.fromOffset(254 - MENU_PAD, 44 - MENU_PAD),
    Size = UDim2.fromOffset(MENU_W + MENU_PAD * 2, MENU_H + MENU_PAD * 2),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    GroupTransparency = 1,
    Visible = false,
    ZIndex = 40,
})
new("UIScale", { Parent = menuCanvas, Scale = 0.98 })
do
    local function menuAsset(fileName)
        return getAssetUrl(fileName)
    end

    -- 陰影：三層黑色圓角矩形，依實機量測校準（左／右：外 1px→9、2..4px→11；
    -- 下方：1px→7、2..3px→9、4..8px→11；底層 bg=12 下換算複合 alpha 0.415/0.25/0.085）
    local shadowDefs = {
        { grow = 4, yoff = 8, radius = 13, trans = 0.915 },
        { grow = 1, yoff = 3, radius = 10, trans = 0.82 },
        { grow = 0, yoff = 1, radius = 9, trans = 0.78 },
    }
    for _, sd in ipairs(shadowDefs) do
        frame({
            Parent = menuCanvas,
            Position = UDim2.fromOffset(MENU_PAD - sd.grow, MENU_PAD - sd.grow + sd.yoff),
            Size = UDim2.fromOffset(MENU_W + sd.grow * 2, MENU_H + sd.grow * 2),
            BackgroundColor3 = Color3.fromRGB(0, 0, 0),
            BackgroundTransparency = sd.trans,
            ZIndex = 1,
            Active = false,
        }, {
            new("UICorner", { CornerRadius = UDim.new(0, sd.radius) }),
        })
    end

    -- 壓克力表面：圓角 8＋不透明雜訊（RGB 42..47、均值 44.5），無邊框與漸層
    local menuSurface = new("CanvasGroup", {
        Parent = menuCanvas,
        Position = UDim2.fromOffset(MENU_PAD, MENU_PAD),
        Size = UDim2.fromOffset(MENU_W, MENU_H),
        BackgroundColor3 = Color3.fromRGB(44, 44, 44),
        BackgroundTransparency = 0,
        BorderSizePixel = 0,
        ClipsDescendants = true,
        ZIndex = 2,
    }, {
        new("UICorner", { CornerRadius = UDim.new(0, 8) }),
    })
    -- 壓克力雜訊（64×64 平鋪、不透明灰階）
    new("ImageLabel", {
        Parent = menuSurface,
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.new(1, 0, 1, 0),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Image = menuAsset("acrylic_noise.png"),
        ImageTransparency = 0,
        ScaleType = Enum.ScaleType.Tile,
        TileSize = UDim2.fromOffset(64, 64),
        ZIndex = 2,
    })

    -- 列幾何（相對於表面）：x=4、寬 222、高 29（節距 33）
    local ROW_X = 4
    local ROW_W = MENU_W - 8 -- 222
    local ROW_H = 29
    local ICON_X = 11 -- 圖示 16×16（表面 x=15..30）
    local ICON_Y = 6.5 -- (29 - 16) / 2
    local TEXT_X = 39 -- 標題文字（表面 x=43，墨跡約 x=44）
    local TITLE_W = 96 -- 標題欄寬（至快捷鍵欄前 10px）
    local ACC_BOX_W = 66
    local ACC_X = MENU_W - 15 - ACC_BOX_W - ROW_X -- 145（表面 x=149，右緣內縮 15）
    local HOVER_TRANS = 1 - 0x0F / 255
    local PRESS_TRANS = 1 - 0x0A / 255
    local ACC_TRANS = 1 - 0xC5 / 255

    local function buildMenuRow(y, text, iconFile, accel, onClick)
        local row = button({
            Parent = menuSurface,
            Position = UDim2.fromOffset(ROW_X, y),
            Size = UDim2.fromOffset(ROW_W, ROW_H),
            BackgroundColor3 = Color3.fromRGB(255, 255, 255),
            BackgroundTransparency = 1,
            ZIndex = 3,
            Active = true,
        }, {
            new("UICorner", { CornerRadius = UDim.new(0, 4) }),
        })
        local url = menuAsset(iconFile)
        if url ~= "" then
            new("ImageLabel", {
                Parent = row,
                Position = UDim2.fromOffset(ICON_X, ICON_Y),
                Size = UDim2.fromOffset(16, 16),
                BackgroundTransparency = 1,
                BorderSizePixel = 0,
                Image = url,
                ImageTransparency = 0,
                ZIndex = 4,
            })
        end
        label({
            Parent = row,
            Position = UDim2.fromOffset(TEXT_X, 0),
            Size = UDim2.fromOffset(TITLE_W, ROW_H),
            Text = text,
            FontFace = FONT_UI,
            TextSize = 19,
            TextColor3 = C.menuText,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextWrapped = false,
            ZIndex = 5,
        })
        if accel then
            label({
                Parent = row,
                Position = UDim2.fromOffset(ACC_X, 0),
                Size = UDim2.fromOffset(ACC_BOX_W, ROW_H),
                Text = accel,
                FontFace = FONT_UI,
                TextSize = 15,
                TextColor3 = Color3.fromRGB(255, 255, 255),
                TextTransparency = ACC_TRANS,
                TextXAlignment = Enum.TextXAlignment.Left,
                TextYAlignment = Enum.TextYAlignment.Center,
                TextWrapped = false,
                ZIndex = 5,
            })
        end
        row.MouseEnter:Connect(function()
            row.BackgroundTransparency = HOVER_TRANS
        end)
        row.MouseLeave:Connect(function()
            row.BackgroundTransparency = 1
        end)
        row.MouseButton1Down:Connect(function()
            row.BackgroundTransparency = PRESS_TRANS
        end)
        row.MouseButton1Up:Connect(function()
            row.BackgroundTransparency = HOVER_TRANS
        end)
        row.Activated:Connect(onClick)
        return row
    end

    buildMenuRow(4, "命令提示字元", "menu_cmd.png", "Ctrl+Shift+2", function()
        closeMenu()
        openNewTab()
    end)
    frame({
        Parent = menuSurface,
        Position = UDim2.fromOffset(0, 36),
        Size = UDim2.fromOffset(MENU_W, 1),
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        BackgroundTransparency = 1 - 0x15 / 255,
        ZIndex = 3,
        Active = false,
    })
    buildMenuRow(40, "設定", "menu_setting.png", "Ctrl+,", function()
        closeMenu()
        showSettings()
    end)
    buildMenuRow(73, "命令選擇區", "menu_palette.png", "Ctrl+Shift+P", function()
        closeMenu()
    end)
    buildMenuRow(106, "關於", "menu_help.png", nil, function()
        closeMenu()
    end)
end

-- 設定 / 關於小面板
local settingsPanel = new("CanvasGroup", {
    Parent = outerFrame,
    AnchorPoint = Vector2.new(0.5, 0.5),
    Position = UDim2.new(0.5, 0, 0.5, 0),
    Size = UDim2.fromOffset(420, 228),
    BackgroundColor3 = Color3.fromRGB(32, 32, 32),
    BackgroundTransparency = 0,
    BorderSizePixel = 0,
    ClipsDescendants = true,
    GroupTransparency = 1,
    Visible = false,
    ZIndex = 45,
}, {
    new("UICorner", { CornerRadius = UDim.new(0, 8) }),
})
new("UIStroke", { Parent = settingsPanel, Color = Color3.fromRGB(64, 64, 64), Thickness = 1 })
label({
    Parent = settingsPanel,
    Position = UDim2.fromOffset(24, 18),
    Size = UDim2.new(1, -48, 0, 28),
    Text = "設定",
    FontFace = FONT_UI_SB,
    TextSize = 20,
    TextColor3 = Color3.fromRGB(255, 255, 255),
    ZIndex = 46,
})
label({
    Parent = settingsPanel,
    Position = UDim2.fromOffset(24, 62),
    Size = UDim2.new(1, -48, 0, 96),
    Text = "Windows Terminal 1.25 預覽版\n預設設定檔：命令提示字元\n色彩配置：Campbell（深色）\n字型：Cascadia Mono 12",
    FontFace = FONT_UI,
    TextSize = 13,
    TextColor3 = Color3.fromRGB(220, 220, 220),
    TextYAlignment = Enum.TextYAlignment.Top,
    ZIndex = 46,
})
do
local settingsOk = button({
    Parent = settingsPanel,
    Position = UDim2.new(1, -112, 1, -52),
    Size = UDim2.fromOffset(88, 32),
    BackgroundColor3 = Color3.fromRGB(96, 205, 255),
    BackgroundTransparency = 0,
    ZIndex = 46,
    Active = true,
}, {
    new("UICorner", { CornerRadius = UDim.new(0, 4) }),
    label({
        Text = "確定",
        FontFace = FONT_UI,
        TextSize = 13,
        TextColor3 = Color3.fromRGB(0, 0, 0),
        Size = UDim2.new(1, 0, 1, 0),
        TextXAlignment = Enum.TextXAlignment.Center,
        TextYAlignment = Enum.TextYAlignment.Center,
        ZIndex = 47,
    }),
})
settingsOk.Activated:Connect(function() hideSettings() end)
end

-- 下拉選單與設定面板平時自 outerFrame 卸下（Parent = nil），
-- 避免拖曳／調整大小時引擎對隱藏子樹（約 180 個 GuiObject）重算版面；
-- 開啟時再接回 outerFrame，關閉動畫結束後再次卸下
menuCanvas.Visible = false
menuCanvas.Parent = nil
settingsPanel.Visible = false
settingsPanel.Parent = nil

-- 調整大小把手
do
    local names = { "n", "s", "e", "w", "ne", "nw", "se", "sw" }
    for _, name in ipairs(names) do
        local h = frame({
            Parent = outerFrame,
            BackgroundTransparency = 1,
            ZIndex = 60,
            Active = true,
        })
        resizeHandles[name] = h
    end
end

-- 最小化後的「工作列」按鈕
local chipFrame = button({
    Parent = root,
    Size = UDim2.fromOffset(224, 40),
    BackgroundColor3 = C.chipBg,
    BackgroundTransparency = 0,
    Visible = false,
    ZIndex = 6,
    Active = true,
    ClipsDescendants = true,
}, {
    new("UICorner", { CornerRadius = UDim.new(0, 8) }),
    new("UIStroke", { Color = Color3.fromRGB(58, 58, 58), Thickness = 1 }),
})
drawCmdIcon(chipFrame, 14, 14, 7)
label({
    Parent = chipFrame,
    Position = UDim2.fromOffset(42, 0),
    Size = UDim2.new(1, -52, 1, -2),
    Text = "Windows 命令提示字元",
    FontFace = FONT_UI,
    TextSize = 13,
    TextColor3 = Color3.fromRGB(240, 240, 240),
    TextYAlignment = Enum.TextYAlignment.Center,
    ZIndex = 7,
})
frame({
    Parent = chipFrame,
    Position = UDim2.fromOffset(104, 36),
    Size = UDim2.fromOffset(16, 3),
    BackgroundColor3 = C.accent,
    BackgroundTransparency = 0,
    ZIndex = 8,
}, {
    new("UICorner", { CornerRadius = UDim.new(0, 2) }),
})

--==========================================================================
-- 版面、動畫與視窗狀態
--==========================================================================
local rebuildTabs, layoutChrome, layoutHandles, renderTerminal, activateTab, setInputText, scrollBy
local tabClickBlockUntil = 0
local bindDragArea

local function activeSession()
    return sessions[activeIndex]
end

local function colCount()
    return math.max(20, math.floor((win.w - 2 - PAD_L - PAD_R) / CELL_W))
end

local function rowCount()
    return math.max(5, math.floor((win.h - BODY_TOP - 1 - PAD_T - PAD_B) / ROW_H))
end

local function mouseDesign()
    local m = UserInputService:GetMouseLocation()
    return Vector2.new(m.X / uiScale, m.Y / uiScale)
end

local function copyRect(r)
    return { x = r.x, y = r.y, w = r.w, h = r.h }
end

local function fullRect()
    return { x = 0, y = 0, w = designW, h = designH }
end

local function halfRect(side)
    local w = math.floor(designW / 2)
    return { x = side == "right" and (designW - w) or 0, y = 0, w = w, h = designH }
end

local function defaultFloatingRect()
    return {
        x = math.max(0, math.floor((designW - WIN_W) / 2)),
        y = math.max(0, math.floor((designH - WIN_H) / 2)),
        w = WIN_W,
        h = WIN_H,
    }
end

local function layoutShadow(moveOnly)
    local show = (not win.minimized) and (not win.closing) and win.state ~= "maximized"
    if moveOnly then
        -- 僅平移：Visible 與 Size 皆未變，只更新陰影位置
        if not show then return end
        for _, s in ipairs(shadowLayers) do
            s.frame.Position = UDim2.fromOffset(win.x - s.grow, win.y - s.grow + s.yoff)
        end
        return
    end
    for _, s in ipairs(shadowLayers) do
        s.frame.Visible = show
        if show then
            s.frame.Position = UDim2.fromOffset(win.x - s.grow, win.y - s.grow + s.yoff)
            s.frame.Size = UDim2.fromOffset(win.w + s.grow * 2, win.h + s.grow * 2)
        end
    end
end

function layoutHandles()
    local w, h = win.w, win.h
    local active = (win.state == "normal") and not win.minimized and not win.closing
    local function set(name, x, y, sw, sh)
        local f = resizeHandles[name]
        f.Visible = active
        f.Position = UDim2.fromOffset(x, y)
        f.Size = UDim2.fromOffset(sw, sh)
    end
    set("n", 0, 0, math.max(10, w - 145), 4)
    set("s", 0, h - 4, w, 4)
    set("w", 0, 0, 4, h)
    set("e", w - 4, 42, 4, math.max(4, h - 46))
    set("nw", 0, 0, 8, 8)
    set("sw", 0, h - 8, 8, 8)
    set("se", w - 8, h - 8, 8, 8)
    set("ne", math.max(0, w - 145), 0, 4, 4)
end

local function applyWindowRect(r, skipRender)
    win.x = round(r.x)
    win.y = round(r.y)
    win.w = math.max(1, round(r.w))
    win.h = math.max(1, round(r.h))
    outerFrame.Position = UDim2.fromOffset(win.x, win.y)
    outerFrame.Size = UDim2.fromOffset(win.w, win.h)
    layoutWindowChrome()
    layoutShadow()
    layoutHandles()
    if not skipRender then
        invalidateRender()
    end
end

-- 僅移動視窗位置：尺寸與狀態未變，不需重排框架、控制點或重繪終端機
local function applyWindowMove(nx, ny)
    nx = round(nx)
    ny = round(ny)
    if nx == win.x and ny == win.y then return end
    win.x = nx
    win.y = ny
    outerFrame.Position = UDim2.fromOffset(win.x, win.y)
    layoutShadow(true)
end

local function easeOutCubic(t)
    return 1 - (1 - t) ^ 3
end

local function easeOutQuad(t)
    return 1 - (1 - t) * (1 - t)
end

local function easeInOutQuad(t)
    if t < 0.5 then return 2 * t * t end
    return 1 - ((-2 * t + 2) ^ 2) / 2
end

local function easeInCubic(t)
    return t * t * t
end

local function cancelAnim()
    win.animToken = (win.animToken or 0) + 1
    return win.animToken
end

local function animateRect(from, to, duration, ease, onUpdate, onDone, skipRender)
    local token = cancelAnim()
    win.animating = true
    local t0 = os.clock()
    local conn
    conn = RunService.Heartbeat:Connect(function()
        if not alive or win.animToken ~= token then
            conn:Disconnect()
            return
        end
        local a = math.clamp((os.clock() - t0) / duration, 0, 1)
        local k = ease and ease(a) or a
        local r = {
            x = from.x + (to.x - from.x) * k,
            y = from.y + (to.y - from.y) * k,
            w = from.w + (to.w - from.w) * k,
            h = from.h + (to.h - from.h) * k,
        }
        if onUpdate then onUpdate(r, a) end
        if a >= 1 then
            conn:Disconnect()
            if win.animToken == token then
                win.animating = false
                win.animTarget = nil
                if onDone then onDone() end
            end
        end
    end)
    return conn
end

local function applyStateVisuals(state)
    win.state = state or "normal"
    local floating = win.state == "normal"
    maxBtnInfo.normalIcon.Visible = floating
    maxBtnInfo.restoreIcon.Visible = not floating
    layoutWindowChrome()
    layoutHandles()
end

-- 視窗控制按鈕狀態（僅切換背景色；白色像素圖示不變色）
-- 關閉鈕底色由 bgParts 子圖層分段填色（配合圓角裁切），最小化/最大化鈕直接用按鈕底色；
-- 關閉鈕另同步右上圓角覆蓋層，使懸停/按下時圓角內側也呈現按鈕紅
local function setCaptionVisual(info, state)
    if info.kind == "close" then
        local parts = info.bgParts
        if state == "none" then
            for _, p in ipairs(parts) do
                p.BackgroundTransparency = 1
            end
            if win.setCloseCorner then
                win.setCloseCorner("none")
            end
        else
            local col = (state == "press") and C.closePress or C.closeHover
            for _, p in ipairs(parts) do
                p.BackgroundColor3 = col
                p.BackgroundTransparency = 0
            end
            if win.setCloseCorner then
                win.setCloseCorner(state)
            end
        end
        return
    end
    local btn = info.btn
    if state == "none" then
        btn.BackgroundTransparency = 1
    else
        btn.BackgroundTransparency = 0
        btn.BackgroundColor3 = (state == "press") and C.press or C.hover
    end
end

local function bindCaption(info, action)
    local btn = info.btn
    local hovering = false
    btn.MouseEnter:Connect(function()
        hovering = true
        setCaptionVisual(info, "hover")
    end)
    btn.MouseLeave:Connect(function()
        hovering = false
        setCaptionVisual(info, "none")
    end)
    btn.MouseButton1Down:Connect(function()
        setCaptionVisual(info, "press")
    end)
    btn.MouseButton1Up:Connect(function()
        setCaptionVisual(info, hovering and "hover" or "none")
    end)
    btn.Activated:Connect(function()
        setCaptionVisual(info, "none")
        action()
    end)
end

--==========================================================================
-- 最小化 / 最大化 / 關閉 / Aero Snap
--==========================================================================
function minimizeWindow()
    if win.minimized or win.closing or win.animating then return end
    closeMenu()
    win.minimized = true
    win.animToken = (win.animToken or 0) + 1
    local token = win.animToken
    win.animating = true
    local fromRect = copyRect(win)
    local c0 = Vector2.new(win.x + win.w / 2, win.y + win.h / 2)
    local chipX = math.floor(designW / 2 - 112)
    local chipY = designH - 52
    local c1 = Vector2.new(chipX + 112, chipY + 20)
    local scale0, scale1 = 1, 0.05
    local t0 = os.clock()
    local dur = 0.22
    local conn
    conn = RunService.Heartbeat:Connect(function()
        if not alive or win.animToken ~= token then conn:Disconnect(); return end
        local a = math.clamp((os.clock() - t0) / dur, 0, 1)
        local k = easeInOutQuad(a)
        local s = scale0 + (scale1 - scale0) * k
        local cx = c0.X + (c1.X - c0.X) * k
        local cy = c0.Y + (c1.Y - c0.Y) * k
        winScale.Scale = s
        outerFrame.Position = UDim2.fromOffset(cx - fromRect.w * s / 2, cy - fromRect.h * s / 2)
        for _, sl in ipairs(shadowLayers) do sl.frame.Visible = false end
        if a >= 1 then
            conn:Disconnect()
            win.animating = false
            outerFrame.Visible = false
            winScale.Scale = 1
            -- 還原外框位置數據（隱藏狀態）
            win.x, win.y, win.w, win.h = fromRect.x, fromRect.y, fromRect.w, fromRect.h
            chipFrame.Position = UDim2.fromOffset(chipX, chipY)
            chipFrame.Visible = true
            chipFrame.Size = UDim2.fromOffset(224, 40)
        end
    end)
end

function restoreFromChip()
    if not win.minimized or win.closing then return end
    closeMenu()
    chipFrame.Visible = false
    win.minimized = false
    local target = copyRect(win)
    if win.state == "maximized" then
        target = fullRect()
    elseif win.state == "snapped-left" then
        target = halfRect("left")
    elseif win.state == "snapped-right" then
        target = halfRect("right")
    end
    -- 動畫由工作列位置放大回目標矩形
    win.animToken = (win.animToken or 0) + 1
    local token = win.animToken
    win.animating = true
    local chipX = math.floor(designW / 2 - 112)
    local chipY = designH - 52
    local c0 = Vector2.new(chipX + 112, chipY + 20)
    local c1 = Vector2.new(target.x + target.w / 2, target.y + target.h / 2)
    outerFrame.Visible = true
    win.x, win.y, win.w, win.h = target.x, target.y, target.w, target.h
    outerFrame.Size = UDim2.fromOffset(target.w, target.h)
    local t0 = os.clock()
    local dur = 0.22
    local conn
    conn = RunService.Heartbeat:Connect(function()
        if not alive or win.animToken ~= token then conn:Disconnect(); return end
        local a = math.clamp((os.clock() - t0) / dur, 0, 1)
        local k = easeOutCubic(a)
        local s = 0.05 + (1 - 0.05) * k
        local cx = c0.X + (c1.X - c0.X) * k
        local cy = c0.Y + (c1.Y - c0.Y) * k
        winScale.Scale = s
        outerFrame.Position = UDim2.fromOffset(cx - target.w * s / 2, cy - target.h * s / 2)
        if a >= 1 then
            conn:Disconnect()
            win.animating = false
            winScale.Scale = 1
            applyWindowRect(target)
            applyStateVisuals(win.state)
            rebuildTabs()
            layoutChrome()
            invalidateRender()
            requestFocus()
        end
    end)
end

local function animateToRect(target, newState, restoreRect, duration)
    local from = copyRect(win)
    win.restoreRect = restoreRect
    applyStateVisuals(newState)
    animateRect(from, target, duration or 0.15, easeOutQuad, function(r)
        applyWindowRect(r, true)
    end, function()
        applyWindowRect(target)
        rebuildTabs()
        layoutChrome()
        invalidateRender()
    end, true)
    -- 記錄動畫目標：視口中途變更而取消動畫時，直接落到換算後的最終矩形而非停在半途
    win.animTarget = copyRect(target)
end

function toggleMaximize()
    if win.minimized or win.closing or win.animating then return end
    closeMenu()
    if win.state == "maximized" then
        local target = win.restoreRect or defaultFloatingRect()
        local keep = target
        animateToRect(target, "normal", nil, 0.16)
        -- animateToRect 會把 restoreRect 設為 nil（第三參數），故保留目標
    elseif win.state == "snapped-left" or win.state == "snapped-right" then
        animateToRect(fullRect(), "maximized", win.restoreRect or defaultFloatingRect(), 0.16)
    else
        local saved = copyRect(win)
        animateToRect(fullRect(), "maximized", saved, 0.16)
    end
    requestFocus()
end

function closeWindow()
    if win.closing then return end
    closeMenu()
    win.closing = true
    win.animToken = (win.animToken or 0) + 1
    local token = win.animToken
    win.animating = true
    if terminalFocused then
        pcall(function() textBox:ReleaseFocus() end)
    end
    local fromRect = copyRect(win)
    local center = Vector2.new(win.x + win.w / 2, win.y + win.h / 2)
    local t0 = os.clock()
    local dur = 0.15
    local conn
    conn = RunService.Heartbeat:Connect(function()
        if not alive or win.animToken ~= token then conn:Disconnect(); return end
        local a = math.clamp((os.clock() - t0) / dur, 0, 1)
        local k = easeInCubic(a)
        local s = 1 - 0.1 * k
        winScale.Scale = s
        outerFrame.Position = UDim2.fromOffset(center.X - fromRect.w * s / 2, center.Y - fromRect.h * s / 2)
        setWindowChromeFade(k * 0.9)
        for _, sl in ipairs(shadowLayers) do
            sl.frame.BackgroundTransparency = math.min(1, sl.frame.BackgroundTransparency + k * 0.1)
        end
        if a >= 1 then
            conn:Disconnect()
            win.animating = false
            cleanup()
        end
    end)
end

local function playOpenAnimation()
    win.animToken = (win.animToken or 0) + 1
    local token = win.animToken
    local base = copyRect(win)
    local center = Vector2.new(base.x + base.w / 2, base.y + base.h / 2)
    local t0 = os.clock()
    local dur = 0.2
    local conn
    conn = RunService.Heartbeat:Connect(function()
        if not alive or win.animToken ~= token then conn:Disconnect(); return end
        local a = math.clamp((os.clock() - t0) / dur, 0, 1)
        local k = easeOutCubic(a)
        local s = 0.92 + 0.08 * k
        winScale.Scale = s
        outerFrame.Position = UDim2.fromOffset(center.X - base.w * s / 2, center.Y - base.h * s / 2)
        setWindowChromeFade(1 - k)
        for _, sl in ipairs(shadowLayers) do
            sl.frame.BackgroundTransparency = (1 - k) + 0.88 * k
        end
        if a >= 1 then
            conn:Disconnect()
            win.animating = false
            winScale.Scale = 1
            applyWindowRect(base)
            setWindowChromeFade(0)
            for _, sl in ipairs(shadowLayers) do
                sl.frame.BackgroundTransparency = 0.88
            end
            layoutShadow()
        end
    end)
end

--==========================================================================
-- 分頁列
--==========================================================================
local function tabMetrics()
    local n = math.max(1, #sessions)
    local tabW
    if n == 1 then
        tabW = 240
    else
        tabW = math.max(90, math.min(240, math.floor(math.min(720, math.max(240, win.w - 139 - 8 - 70)) / n)))
    end
    -- 分頁列起點 x=9（實窗分頁填色 x=9..248）；+ 鈕、分隔線與下拉鈕位置皆量自實窗
    local plusX = 9 + n * tabW + 5
    local sepX = plusX + 32
    local chevX = sepX
    return tabW, plusX, sepX, chevX
end

function layoutChrome()
    local tabW, plusX, sepX, chevX = tabMetrics()
    win.tabW, win.plusX, win.sepX, win.chevX = tabW, plusX, sepX, chevX
    plusBtn.Position = UDim2.fromOffset(plusX, 8)
    sepFrame.Position = UDim2.fromOffset(sepX, 13)
    footerLine.Position = UDim2.fromOffset(plusX - 4, TITLEBAR_H)
    chevronBtn.Position = UDim2.fromOffset(chevX, 8)
    if menuOpen then
        -- 與 WinUI SplitButton 的 BottomEdgeAlignedLeft 一致：對齊「+」鈕左緣
        menuCanvas.Position = UDim2.fromOffset(plusX - MENU_PAD, 44 - MENU_PAD)
    end
end

-- 分頁底部「腳部」（flare）、左右側邊線與底線補片：僅使用中分頁顯示
local function setTabFlare(t, on)
    t.flareL.Visible = on
    t.flareR.Visible = on
    t.overlayL.Visible = on
    t.overlayR.Visible = on
    t.lineL.Visible = on
    t.lineR.Visible = on
    t.lineBottomL.Visible = on
    t.arcEdgeL.Visible = on
    t.arcEdgeR.Visible = on
    t.lineBottomR.Visible = on
    t.footerFixR.Visible = on
end

function rebuildTabs()
    for _, t in ipairs(tabs) do
        if t.root and t.root.Parent then t.root:Destroy() end
        if t.content and t.content.Parent then t.content:Destroy() end
    end
    tabs = {}
    hoverPillOwner = nil
    tabHoverPill.Visible = false
    local tabW = tabMetrics()
    for i, s in ipairs(sessions) do
        local active = (i == activeIndex)
        local x = 9 + (i - 1) * tabW
        local t = { index = i, active = active, hovered = false, closeHovered = false, w = tabW, x = x }
        local rootTab = frame({
            Parent = tabLayer,
            Position = UDim2.fromOffset(x, 9),
            Size = UDim2.fromOffset(tabW, 32),
            BackgroundTransparency = 1,
            ClipsDescendants = false,
            ZIndex = 3,
        })
        t.root = rootTab

        -- 分頁本體：與本文區同色、無外框，僅上方兩角圓角 8（實測半徑 8）
        local fill = frame({
            Parent = rootTab,
            Position = UDim2.fromOffset(0, 0),
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundColor3 = C.bg,
            BackgroundTransparency = active and 0 or 1,
            ZIndex = 4,
        }, { new("UICorner", { CornerRadius = UDim.new(0, 8) }) })
        -- 使用中分頁：蓋掉下方圓角使底部成直角，直接與本文區相接
        local bottomCover = frame({
            Parent = rootTab,
            Position = UDim2.fromOffset(0, 20),
            Size = UDim2.new(1, 0, 0, 12),
            BackgroundColor3 = C.bg,
            BackgroundTransparency = 0,
            ZIndex = 5,
            Visible = active,
        })

        -- 使用中分頁底部的內凹圓角（flare）：
        -- 深色 4×4 角塊 + 標題列色的圓角遮罩（半徑 4.5）。
        -- 左側遮罩位於 rel (-9,1)、大小 9×31（只從視窗 y=10 開始，不蓋到視窗左上圓角；
        -- 下緣仍在 y=40，維持半徑 4.5 的內凹弧）；右側位於 rel (tabW,-9)、大小 9×41。
        -- 遮罩下緣形成以分頁邊緣為中心的半圓缺口，切出約 4.5px 的凹弧，
        -- 讓分頁底緣順著弧線外擴、融入本文區。
        -- 遮罩本身覆蓋在標題列上，未切到的部分與標題列同色，看起來只剩弧線。
        local flareL = frame({
            Parent = rootTab,
            Position = UDim2.fromOffset(-4, 28),
            Size = UDim2.fromOffset(4, 4),
            BackgroundColor3 = C.bg,
            BackgroundTransparency = 0,
            ZIndex = 6,
            Visible = active,
        })
        local flareR = frame({
            Parent = rootTab,
            Position = UDim2.fromOffset(tabW, 28),
            Size = UDim2.fromOffset(4, 4),
            BackgroundColor3 = C.bg,
            BackgroundTransparency = 0,
            ZIndex = 6,
            Visible = active,
        })
        -- 左側遮罩只從視窗 y=10 開始（原 -9 會蓋到視窗左上圓角與外框）；
        -- 高度 31 維持下緣 y=40 與半徑 4.5 的內凹弧不變。
        local overlayL = frame({
            Parent = rootTab,
            Position = UDim2.fromOffset(-9, 1),
            Size = UDim2.fromOffset(9, 31),
            BackgroundColor3 = C.titlebar,
            BackgroundTransparency = 0,
            ZIndex = 7,
            Active = false,
            Visible = active,
        }, { new("UICorner", { CornerRadius = UDim.new(0, 4.5) }) })
        local overlayR = frame({
            Parent = rootTab,
            Position = UDim2.fromOffset(tabW, -9),
            Size = UDim2.fromOffset(9, 41),
            BackgroundColor3 = C.titlebar,
            BackgroundTransparency = 0,
            ZIndex = 7,
            Active = false,
            Visible = active,
        }, { new("UICorner", { CornerRadius = UDim.new(0, 4.5) }) })

        -- 分頁左右兩側的 1px 暗線（#292929，y = 16..37）
        local lineL = frame({
            Parent = rootTab,
            Position = UDim2.fromOffset(-1, 7),
            Size = UDim2.fromOffset(1, 22),
            BackgroundColor3 = C.line,
            BackgroundTransparency = 0,
            ZIndex = 8,
            Visible = active,
        })
        local lineR = frame({
            Parent = rootTab,
            Position = UDim2.fromOffset(tabW, 7),
            Size = UDim2.fromOffset(1, 22),
            BackgroundColor3 = C.line,
            BackgroundTransparency = 0,
            ZIndex = 8,
            Visible = active,
        })

        -- 底線（y = 40）補片：左側 x = 0..3、右側 x = 252..253 為一般底線 #292929；
        -- 弧線最外緣 x = 4 / 251 為抗鋸齒混合色 (38,38,38)；
        -- 右側 x = 254 還原為尾端深色底線 #252525（蓋掉遮罩邊緣的混色）。
        local function tailPiece(px, py, pw, color)
            return frame({
                Parent = rootTab,
                Position = UDim2.fromOffset(px, py),
                Size = UDim2.fromOffset(pw, 1),
                BackgroundColor3 = color,
                BackgroundTransparency = 0,
                ZIndex = 8,
                Visible = active,
            })
        end
        local lineBottomL = tailPiece(-8, 31, 4, C.line)
        local arcEdgeL = tailPiece(-4, 31, 1, Color3.fromRGB(38, 38, 38))
        local arcEdgeR = tailPiece(tabW + 3, 31, 1, Color3.fromRGB(38, 38, 38))
        local lineBottomR = tailPiece(tabW + 4, 31, 2, C.line)
        local footerFixR = tailPiece(tabW + 6, 31, 2, Color3.fromRGB(37, 37, 37))

        t.fill, t.bottomCover = fill, bottomCover
        t.flareL, t.flareR, t.overlayL, t.overlayR = flareL, flareR, overlayL, overlayR
        t.lineL, t.lineR, t.lineBottomL, t.arcEdgeL, t.arcEdgeR = lineL, lineR, lineBottomL, arcEdgeL, arcEdgeR
        t.lineBottomR, t.footerFixR = lineBottomR, footerFixR

        -- 圖示、標題、點擊區與關閉鈕放在直屬 tabLayer 的 content 圖層（Z6），
        -- 高於滑鼠停留底色（Z5），避免被底色或相鄰分頁的遮罩覆蓋。
        local content = frame({
            Parent = tabLayer,
            Position = UDim2.fromOffset(x, 9),
            Size = UDim2.fromOffset(tabW, 32),
            BackgroundTransparency = 1,
            ClipsDescendants = false,
            ZIndex = 6,
            Active = false,
        })
        t.content = content

        drawCmdIcon(content, 9, 10, 8)

        -- 分頁標題：Segoe UI Variable 17px + 0.2px 白色描邊（模擬 Semibold）。
        -- 實窗量測「命令提示字元」為 73×11px（x=44..116, y=20..30，峰值 255、平均亮度 207）；
        -- 此設定得到 x=44..116、平均亮度 206、峰值 250，寬高與筆畫密度均吻合。
        local titleLabel = label({
            Parent = content,
            Position = UDim2.fromOffset(35, 5),
            Size = UDim2.new(1, -35 - 30, 0, 22),
            Text = s.title or DEFAULT_TAB_TITLE,
            FontFace = FONT_UI,
            TextSize = 17,
            TextColor3 = active and C.tabText or C.tabTextInactive,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Center,
            TextTruncate = Enum.TextTruncate.AtEnd,
            ZIndex = 9,
        }, {
            new("UIStroke", {
                Color = Color3.fromRGB(255, 255, 255),
                Thickness = 0.2,
                Transparency = 0,
                ApplyStrokeMode = Enum.ApplyStrokeMode.Contextual,
            }),
        })
        t.titleLabel = titleLabel

        local hit = button({
            Parent = content,
            Position = UDim2.fromOffset(0, 0),
            Size = UDim2.new(1, 0, 1, 0),
            BackgroundTransparency = 1,
            ZIndex = 6,
            Active = true,
        })
        t.hit = hit
        bindDragArea(hit, "tab")

        local closeBtn = button({
            Parent = content,
            Position = UDim2.fromOffset(tabW - 36, 1),
            Size = UDim2.fromOffset(28, 28),
            BackgroundColor3 = Color3.fromRGB(47, 47, 47),
            BackgroundTransparency = 1,
            ZIndex = 10,
            Active = true,
        }, { new("UICorner", { CornerRadius = UDim.new(0, 4) }) })
        -- 關閉鈕 X 像素圖：9×9 位於 closeBtn 內 (10,10)，即視窗座標 x=223..231、y=20..28
        local xa = makeTabX(closeBtn, 10, 10, active and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(210, 210, 210), 11)
        t.closeBtn, t.xa, t.xb = closeBtn, xa, nil

        hit.MouseEnter:Connect(function()
            t.hovered = true
            if not t.active then
                hoverPillOwner = t
                tabHoverPill.Position = UDim2.fromOffset(x + 4, 13)
                tabHoverPill.Size = UDim2.fromOffset(tabW - 8, 24)
                tabHoverPill.Visible = true
            end
        end)
        hit.MouseLeave:Connect(function()
            t.hovered = false
            if hoverPillOwner == t then
                hoverPillOwner = nil
                tabHoverPill.Visible = false
            end
        end)
        hit.Activated:Connect(function()
            if os.clock() < tabClickBlockUntil then
                tabClickBlockUntil = 0
                return
            end
            if t.index ~= activeIndex then
                activateTab(t.index)
            else
                requestFocus()
            end
        end)
        closeBtn.MouseEnter:Connect(function()
            closeBtn.BackgroundTransparency = 0
            setXColor(xa, xb, Color3.fromRGB(255, 255, 255))
        end)
        closeBtn.MouseLeave:Connect(function()
            closeBtn.BackgroundTransparency = 1
            setXColor(xa, xb, t.active and Color3.fromRGB(255, 255, 255) or Color3.fromRGB(210, 210, 210))
        end)
        closeBtn.Activated:Connect(function()
            closeTabAt(t.index)
        end)

        tabs[#tabs + 1] = t
    end
end

function updateTabTitles()
    for i, t in ipairs(tabs) do
        local s = sessions[i]
        if s and t.titleLabel then
            t.titleLabel.Text = s.title or DEFAULT_TAB_TITLE
        end
    end
end

function activateTab(i)
    if not sessions[i] then return end
    if activeIndex == i then
        requestFocus()
        return
    end
    activeIndex = i
    rebuildTabs()
    layoutChrome()
    invalidateRender()
    requestFocus()
end

function closeTabAt(i)
    local s = sessions[i]
    if not s then return end
    if #sessions <= 1 then
        closeWindow()
        return
    end
    s._destroyed = true
    table.remove(sessions, i)
    if activeIndex > #sessions then
        activeIndex = #sessions
    elseif activeIndex > i then
        activeIndex = activeIndex - 1
    end
    rebuildTabs()
    layoutChrome()
    invalidateRender()
    requestFocus()
end

local BANNER_LINES = {
    "Roblox Terminal [版本 0.0.1 Beta]",
    "By RealZack (maybeisrealzack)",
    "",
}

local function initSessionLines(s)
    for _, l in ipairs(BANNER_LINES) do addLine(s, l) end
end

function openNewTab()
    if #sessions >= MAX_TABS then return end
    local s = newSession()
    s.id = #sessions + 1
    initSessionLines(s)
    sessions[#sessions + 1] = s
    activeIndex = #sessions
    rebuildTabs()
    layoutChrome()
    invalidateRender()
    requestFocus()
end

--==========================================================================
-- 下拉功能表與設定面板
--==========================================================================
local menuScale = menuCanvas:FindFirstChildOfClass("UIScale")
local menuToken = 0
local settingsToken = 0
win.menuTweens = {}
function win.cancelMenuTweens()
    for _, t in ipairs(win.menuTweens) do
        pcall(function() t:Cancel() end)
    end
    table.clear(win.menuTweens)
end

function closeMenu()
    if not menuOpen then
        win.menuOpen = false
        return
    end
    menuOpen = false
    win.menuOpen = false
    menuToken = menuToken + 1
    local token = menuToken
    win.cancelMenuTweens()
    local baseX = win.plusX or 253
    local info = TweenInfo.new(0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.In)
    local t1 = TweenService:Create(menuCanvas, info, { GroupTransparency = 1, Position = UDim2.fromOffset(baseX - MENU_PAD, 38 - MENU_PAD) })
    local t2 = TweenService:Create(menuScale, info, { Scale = 0.98 })
    t1:Play()
    t2:Play()
    win.menuTweens[#win.menuTweens + 1] = t1
    win.menuTweens[#win.menuTweens + 1] = t2
    task.delay(0.11, function()
        if alive and token == menuToken and not menuOpen then
            menuCanvas.Visible = false
            menuCanvas.Parent = nil
        end
    end)
end

function toggleMenu()
    if menuOpen then
        closeMenu()
        requestFocus()
        return
    end
    if win.settingsOpen then hideSettings() end
    menuOpen = true
    win.menuOpen = true
    menuToken = menuToken + 1
    win.cancelMenuTweens()
    local baseX = win.plusX or 253
    if menuCanvas.Parent == nil then menuCanvas.Parent = outerFrame end
    menuCanvas.Position = UDim2.fromOffset(baseX - MENU_PAD, 38 - MENU_PAD)
    menuCanvas.Visible = true
    menuCanvas.GroupTransparency = 1
    menuScale.Scale = 0.98
    -- WinUI Flyout 開啟動畫：167ms QuartOut，位移 6px + 輕微放大 + 淡入
    local info = TweenInfo.new(0.167, Enum.EasingStyle.Quart, Enum.EasingDirection.Out)
    local t1 = TweenService:Create(menuCanvas, info, { GroupTransparency = 0, Position = UDim2.fromOffset(baseX - MENU_PAD, 44 - MENU_PAD) })
    local t2 = TweenService:Create(menuScale, info, { Scale = 1 })
    t1:Play()
    t2:Play()
    win.menuTweens[#win.menuTweens + 1] = t1
    win.menuTweens[#win.menuTweens + 1] = t2
end

local settingsScale = new("UIScale", { Parent = settingsPanel, Scale = 1 })

function showSettings()
    if win.settingsOpen then return end
    win.settingsOpen = true
    settingsToken = settingsToken + 1
    if settingsPanel.Parent == nil then settingsPanel.Parent = outerFrame end
    settingsPanel.Visible = true
    settingsPanel.GroupTransparency = 1
    settingsScale.Scale = 0.96
    TweenService:Create(settingsPanel, TweenInfo.new(0.14, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { GroupTransparency = 0 }):Play()
    TweenService:Create(settingsScale, TweenInfo.new(0.16, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { Scale = 1 }):Play()
end

function hideSettings()
    if not win.settingsOpen then return end
    win.settingsOpen = false
    settingsToken = settingsToken + 1
    local token = settingsToken
    TweenService:Create(settingsPanel, TweenInfo.new(0.1, Enum.EasingStyle.Quad, Enum.EasingDirection.In), { GroupTransparency = 1 }):Play()
    task.delay(0.11, function()
        if alive and token == settingsToken and not win.settingsOpen then
            settingsPanel.Visible = false
            settingsPanel.Parent = nil
        end
    end)
    requestFocus()
end

--==========================================================================
-- 按鈕連接與懸停效果
--==========================================================================
bindCaption(minBtnInfo, minimizeWindow)
bindCaption(maxBtnInfo, toggleMaximize)
bindCaption(closeBtnInfo, closeWindow)

new("UICorner", { Parent = plusBtn, CornerRadius = UDim.new(0, 4) })
new("UICorner", { Parent = chevronBtn, CornerRadius = UDim.new(0, 4) })

local function bindIconButton(btn, onClick)
    btn.MouseEnter:Connect(function()
        btn.BackgroundTransparency = 0
        btn.BackgroundColor3 = C.hover
    end)
    btn.MouseLeave:Connect(function()
        btn.BackgroundTransparency = 1
    end)
    btn.MouseButton1Down:Connect(function()
        btn.BackgroundTransparency = 0
        btn.BackgroundColor3 = C.press
    end)
    btn.MouseButton1Up:Connect(function()
        btn.BackgroundTransparency = 0
        btn.BackgroundColor3 = C.hover
    end)
    btn.Activated:Connect(function()
        onClick()
    end)
end

bindIconButton(plusBtn, function()
    if win.settingsOpen then hideSettings() end
    closeMenu()
    openNewTab()
end)

bindIconButton(chevronBtn, function()
    toggleMenu()
end)

chipFrame.MouseEnter:Connect(function()
    chipFrame.BackgroundColor3 = C.chipHover
end)
chipFrame.MouseLeave:Connect(function()
    chipFrame.BackgroundColor3 = C.chipBg
end)
chipFrame.Activated:Connect(function()
    restoreFromChip()
end)

--==========================================================================
-- 拖曳移動、Aero Snap、調整大小、滾輪
--==========================================================================
local dragState = nil
do
local snapVisible = false

local function computeSnapZone(m)
    if m.Y <= 2 then return "max" end
    if m.X <= 2 then return "left" end
    if m.X >= designW - 2 then return "right" end
    return nil
end

local function hideSnapPreview()
    if snapVisible then
        snapVisible = false
        previewState = nil
        snapPreview.BackgroundTransparency = 1
        snapPreview.Visible = false
    end
end

local function showSnapPreview(zone)
    local r
    if zone == "max" then r = fullRect()
    elseif zone == "left" then r = halfRect("left")
    elseif zone == "right" then r = halfRect("right")
    else return end
    if previewState ~= zone then
        previewState = zone
        snapPreview.Position = UDim2.fromOffset(r.x + 4, r.y + 4)
        snapPreview.Size = UDim2.fromOffset(r.w - 8, r.h - 8)
    end
    if not snapVisible then
        snapVisible = true
        snapPreview.Visible = true
        snapPreview.BackgroundTransparency = 1
        TweenService:Create(snapPreview, TweenInfo.new(0.12, Enum.EasingStyle.Quad, Enum.EasingDirection.Out), { BackgroundTransparency = 0.25 }):Play()
    end
end

-- 拖曳節流：搬家視窗時，引擎會為每個字圖重新計算版面。
-- 實測 2080 個字圖每幀搬移約 +4.8ms（約 1.73us/字圖）、固定成本（外框、陰影）約 +1.2ms。
-- 字圖多時把位置更新間隔拉長（上限 19ms，仍 ≥50Hz），讓幀率維持在 ~165fps 以上；
-- 文字少時 interval=0，完全不節流。文字內容不變，只在結束前補上最後位置。
local MOVE_FIXED_MS = 1.2
local MOVE_GLYPH_MS = 0.00173
local function dragMoveInterval()
    local costMs = MOVE_FIXED_MS + MOVE_GLYPH_MS * (win.renderedTextEls or 0)
    if costMs <= 1.58 then return 0 end
    return math.clamp(costMs * 0.0035, 0.005, 0.019)
end

-- 調整大小時：字圖多時沿用拖曳節流只更新框架（不重繪終端機），放開後一次重排；
-- 文字少時仍即時重排，維持原有流暢感
local RESIZE_LIVE_MAX_ELS = 350
local function resizeLiveRender()
    return (win.renderedTextEls or 0) <= RESIZE_LIVE_MAX_ELS
end

local function applyResizeRect(r)
    if r.x == win.x and r.y == win.y and r.w == win.w and r.h == win.h then return end
    local oldTabW = win.tabW
    applyWindowRect(r, true)
    if #sessions > 1 then
        local newTabW = tabMetrics()
        if newTabW ~= oldTabW then rebuildTabs() end
    end
    layoutChrome()
    if resizeLiveRender() then
        invalidateRender()
    end
    if win.refreshScrollbarOnly then win.refreshScrollbarOnly(activeSession()) end
end

local function beginWindowDrag(kind, pressPos)
    if win.closing or win.minimized or win.animating then return end
    closeMenu()
    if win.settingsOpen then hideSettings() end
    dragState = {
        mode = "move",
        kind = kind,
        pressPos = pressPos,
        moved = false,
        preDragRect = copyRect(win),
        zone = nil,
        lastMoveTime = 0,
        pendingX = nil,
        pendingY = nil,
    }
end

function bindDragArea(obj, kind)
    local function tryStart(m)
        if dragState then return end
        if kind == "titlebar" then
            local rx = m.X - win.x
            local ry = m.Y - win.y
            if ry < 0 or ry > TITLEBAR_H then return end
            if rx < (win.chevX or 286) + 28 then return end
            if rx >= win.w - 139 then return end
        end
        beginWindowDrag(kind, m)
    end
    if obj:IsA("GuiButton") then
        obj.MouseButton1Down:Connect(function()
            tryStart(mouseDesign())
        end)
    else
        obj.InputBegan:Connect(function(input)
            local ut = input.UserInputType
            if ut == Enum.UserInputType.MouseButton1 or ut == Enum.UserInputType.Touch then
                tryStart(mouseDesign())
            end
        end)
    end
end

local function updateDrag(m)
    local ds = dragState
    if not ds.moved then
        local dx = m.X - ds.pressPos.X
        local dy = m.Y - ds.pressPos.Y
        if dx * dx + dy * dy < 16 then return end
        ds.moved = true
        if ds.kind == "tab" then tabClickBlockUntil = math.huge end
        cancelAnim()
        win.animating = false
        if win.state ~= "normal" then
            local rr = copyRect(win.restoreRect or defaultFloatingRect())
            local fracX = math.clamp((ds.pressPos.X - win.x) / math.max(1, win.w), 0, 1)
            local fracY = math.clamp((ds.pressPos.Y - win.y) / math.max(1, win.h), 0, 0.1)
            ds.offsetX = rr.w * fracX
            ds.offsetY = math.clamp(rr.h * fracY, 0, 20)
            ds.preDragRect = rr
            applyStateVisuals("normal")
            applyWindowRect(rr, true)
            rebuildTabs()
            layoutChrome()
            invalidateRender()
        else
            ds.offsetX = ds.pressPos.X - win.x
            ds.offsetY = ds.pressPos.Y - win.y
        end
    end
    local nx = m.X - ds.offsetX
    local ny = math.max(0, m.Y - ds.offsetY)
    local now = os.clock()
    local interval = dragMoveInterval()
    if interval > 0 and now - ds.lastMoveTime < interval then
        -- 尚未到下一個更新時段：先記住目標位置，由 Heartbeat 或放開時補上
        ds.pendingX, ds.pendingY = nx, ny
    else
        ds.pendingX, ds.pendingY = nil, nil
        ds.lastMoveTime = now
        applyWindowMove(nx, ny)
    end
    local zone = computeSnapZone(m)
    ds.zone = zone
    if zone then showSnapPreview(zone) else hideSnapPreview() end
end

local function updateResize(m)
    local ds = dragState
    local dx = m.X - ds.pressPos.X
    local dy = m.Y - ds.pressPos.Y
    if not ds.moved then
        if dx * dx + dy * dy < 4 then return end
        ds.moved = true
        cancelAnim()
        win.animating = false
    end
    local sr = ds.startRect
    local edge = ds.edge
    local left, top, right, bottom = sr.x, sr.y, sr.x + sr.w, sr.y + sr.h
    if edge:find("e", 1, true) then right = math.max(left + MIN_WIN_W, sr.x + sr.w + dx) end
    if edge:find("s", 1, true) then bottom = math.max(top + MIN_WIN_H, sr.y + sr.h + dy) end
    if edge:find("w", 1, true) then left = math.min(math.max(0, sr.x + dx), right - MIN_WIN_W) end
    if edge:find("n", 1, true) then top = math.min(math.max(0, sr.y + dy), bottom - MIN_WIN_H) end
    local r = {
        x = round(left),
        y = round(top),
        w = math.max(1, round(right - left)),
        h = math.max(1, round(bottom - top)),
    }
    local pending = ds.pendingRect
    if r.x == win.x and r.y == win.y and r.w == win.w and r.h == win.h then
        ds.pendingRect = nil
        return
    end
    if pending and r.x == pending.x and r.y == pending.y and r.w == pending.w and r.h == pending.h then
        return
    end
    local now = os.clock()
    local interval = dragMoveInterval()
    if interval > 0 and now - ds.lastMoveTime < interval then
        ds.pendingRect = r
    else
        ds.pendingRect = nil
        ds.lastMoveTime = now
        applyResizeRect(r)
    end
end

local function finishDrag()
    local ds = dragState
    dragState = nil
    if not ds then return end
    if ds.mode == "move" then
        if ds.pendingX ~= nil then
            applyWindowMove(ds.pendingX, ds.pendingY)
            ds.pendingX, ds.pendingY = nil, nil
        end
        hideSnapPreview()
        if not ds.moved then
            if ds.kind == "titlebar" then
                local now = os.clock()
                if now - (win.lastTitleClick or 0) <= 0.35 then
                    win.lastTitleClick = 0
                    toggleMaximize()
                else
                    win.lastTitleClick = now
                    requestFocus()
                end
            end
            return
        end
        if ds.kind == "tab" then
            task.delay(0.2, function()
                if tabClickBlockUntil == math.huge then tabClickBlockUntil = 0 end
            end)
        end
        local zone = ds.zone
        if zone == "max" then
            animateToRect(fullRect(), "maximized", ds.preDragRect or defaultFloatingRect(), 0.16)
        elseif zone == "left" or zone == "right" then
            animateToRect(halfRect(zone), "snapped-" .. zone, ds.preDragRect or defaultFloatingRect(), 0.15)
        end
        requestFocus()
    elseif ds.moved then
        if ds.pendingRect then
            applyResizeRect(ds.pendingRect)
            ds.pendingRect = nil
        end
        -- 節流期間略過的重繪（或最終欄列數）在此一次補上
        invalidateRender()
        requestFocus()
    end
end

local function beginResize(edge, pressPos)
    if win.closing or win.minimized or win.animating or win.state ~= "normal" then return end
    closeMenu()
    if win.settingsOpen then hideSettings() end
    dragState = {
        mode = "resize",
        edge = edge,
        pressPos = pressPos,
        moved = false,
        startRect = copyRect(win),
        lastMoveTime = 0,
        pendingRect = nil,
    }
end

for edge, h in pairs(resizeHandles) do
    h.InputBegan:Connect(function(input)
        if dragState then return end
        local ut = input.UserInputType
        if ut == Enum.UserInputType.MouseButton1 or ut == Enum.UserInputType.Touch then
            beginResize(edge, mouseDesign())
        end
    end)
end

bindDragArea(titlebar, "titlebar")

track(UserInputService.InputChanged:Connect(function(input)
    local ut = input.UserInputType
    if ut == Enum.UserInputType.MouseMovement or ut == Enum.UserInputType.Touch then
        if dragState then
            local m = mouseDesign()
            if dragState.mode == "move" then
                updateDrag(m)
            else
                updateResize(m)
            end
        end
    elseif ut == Enum.UserInputType.MouseWheel then
        if dragState or win.minimized or win.closing then return end
        local m = mouseDesign()
        local s = activeSession()
        if not s then return end
        if m.X >= win.x and m.X <= win.x + win.w and m.Y >= win.y + BODY_TOP and m.Y <= win.y + win.h then
            if win.settingsOpen then return end
            local dz = input.Position.Z
            if dz ~= 0 then
                scrollBy(s, dz * 3)
            end
        end
    end
end))

track(UserInputService.InputEnded:Connect(function(input)
    if not dragState then return end
    local ut = input.UserInputType
    if ut == Enum.UserInputType.MouseButton1 or ut == Enum.UserInputType.Touch then
        finishDrag()
    end
end))

-- 節流期間若滑鼠停住不再觸發 InputChanged，仍在下一個時段補上最後位置／尺寸
track(RunService.Heartbeat:Connect(function()
    local ds = dragState
    if not ds then return end
    local now = os.clock()
    if ds.mode == "move" then
        if ds.pendingX == nil then return end
        if now - ds.lastMoveTime >= dragMoveInterval() then
            local px, py = ds.pendingX, ds.pendingY
            ds.pendingX, ds.pendingY = nil, nil
            ds.lastMoveTime = now
            applyWindowMove(px, py)
        end
    elseif ds.pendingRect ~= nil then
        if now - ds.lastMoveTime >= dragMoveInterval() then
            local r = ds.pendingRect
            ds.pendingRect = nil
            ds.lastMoveTime = now
            applyResizeRect(r)
        end
    end
end))

end

--==========================================================================
-- 文字輸入、焦點與鍵盤
--==========================================================================
do
local focusToken = 0
local function resetImeBoxStyle()
    textBox.Position = UDim2.fromOffset(PAD_L, PAD_T)
    textBox.Size = UDim2.new(1, -PAD_L - PAD_R, 1, -PAD_T - PAD_B)
    textBox.TextSize = 1
    textBox.TextColor3 = C.bg
    textBox.TextTransparency = 1
    textBox.TextXAlignment = Enum.TextXAlignment.Center
    textBox.TextYAlignment = Enum.TextYAlignment.Center
end

local function measureImeBase(text)
    ime.probe.Text = text or ""
    ime.baseX = ime.probe.TextBounds.X
    return ime.baseX
end

-- 同步隱藏 TextBox 的鏡像文字，並以量測用 TextLabel 記錄無組字時的基準寬度
local function syncHiddenInput(s, caret)
    caret = caret or s.caret
    suppressSync = true
    textBox.Text = s.input
    textBox.CursorPosition = byteLenForCaret(s.input, caret) + 1
    suppressSync = false
    measureImeBase(s.input)
end

local function positionImeBox()
    if cursorState.visible then
        textBox.Position = UDim2.fromOffset(cursorState.x, cursorState.y - 2)
        textBox.Size = UDim2.new(1, -(cursorState.x + PAD_R), 0, 26)
    else
        textBox.Position = UDim2.fromOffset(PAD_L, PAD_T - 2)
        textBox.Size = UDim2.new(1, -PAD_L - PAD_R, 0, 26)
    end
end

local function startImeCompose(s)
    if ime.composing then return end
    ime.composing = true
    ime.hadWidth = false
    ime.savedCaret = s.caret
    -- 組字開始：清空原生文字（IME 組字不受影響），只留下原生 preedit
    suppressSync = true
    textBox.Text = ""
    textBox.CursorPosition = 1
    suppressSync = false
    textBox.TextSize = TEXT_SIZE
    textBox.TextColor3 = s.fg or C.fg
    textBox.TextTransparency = 0
    textBox.TextXAlignment = Enum.TextXAlignment.Left
    textBox.TextYAlignment = Enum.TextYAlignment.Top
    positionImeBox()
    ime.preeditW = textBox.TextBounds.X
    ime.hadWidth = ime.preeditW > 0.5
    s.lastInputTime = os.clock()
    s.completion = nil
    invalidateRender()
end

local function endImeCompose(s, committed)
    if not ime.composing then return end
    ime.composing = false
    ime.hadWidth = false
    ime.preeditW = 0
    if committed and committed ~= "" then
        local added = utf8.len(committed)
        if added then
            local total = utf8CharCount(s.input)
            local caret = math.clamp(ime.savedCaret, 0, total)
            local bytePos = byteLenForCaret(s.input, caret)
            s.input = s.input:sub(1, bytePos) .. committed .. s.input:sub(bytePos + 1)
            s.caret = caret + added
            s.lastInputTime = os.clock()
            s.autoFollow = true
            s.completion = nil
        end
    end
    resetImeBoxStyle()
    syncHiddenInput(s)
    invalidateRender()
end

local function onFocusGained()
    if not alive then return end
    if ime.composing then
        ime.composing = false
        ime.hadWidth = false
        ime.preeditW = 0
        resetImeBoxStyle()
    end
    terminalFocused = true
    wantFocus = true
    local s = activeSession()
    if s then
        syncHiddenInput(s)
        s.lastInputTime = os.clock()
    end
    invalidateRender()
end

function requestFocus()
    wantFocus = true
    if menuOpen then closeMenu() end
    if win.closing or win.minimized then return end
    focusToken = focusToken + 1
    local token = focusToken
    task.defer(function()
        if not alive or not wantFocus or win.closing or win.minimized or focusToken ~= token then return end
        -- 等 Enter 造成的 FocusLost 流程完全結束後再抓焦點；否則 Roblox 會進入
        -- 「IsFocused() 為真但不再觸發 Focused」的狀態，終端機會誤判為失焦
        RunService.Heartbeat:Wait()
        for _ = 1, 3 do
            if not alive or not wantFocus or win.closing or win.minimized or focusToken ~= token then return end
            if textBox:IsFocused() then break end
            pcall(function() textBox:CaptureFocus() end)
            RunService.Heartbeat:Wait()
        end
        if alive and wantFocus and not win.closing and not win.minimized and focusToken == token
            and textBox:IsFocused() and not terminalFocused then
            onFocusGained()
        end
    end)
end

function scrollBy(s, delta)
    if not s or delta == 0 then return end
    local total = s._totalRows or 0
    local rows = rowCount()
    local maxTop = math.max(1, total - rows + 1)
    local limit = math.max(maxTop, s.followTop or maxTop)
    local top = s.viewTop or (s.autoFollow and limit or 1)
    if delta > 0 then
        -- 向上回捲：頂端列號變小，文字往下移動
        local newTop = math.max(1, top - delta)
        if newTop < top then
            s.viewTop = newTop
            s.autoFollow = false
            s.lastInputTime = os.clock()
            invalidateRender()
        end
    else
        if s.autoFollow then return end
        local newTop = math.min(limit, top - delta)
        if newTop >= limit then
            newTop = limit
            s.autoFollow = true
        end
        if newTop ~= top or not s.autoFollow then
            s.viewTop = newTop
            s.lastInputTime = os.clock()
            invalidateRender()
        end
    end
end

function setInputText(s, text, caret)
    if not s then return end
    text = text or ""
    if not utf8.len(text) then text = "" end
    local charCount = utf8.len(text) or 0
    caret = math.clamp(caret or charCount, 0, charCount)
    s.input = text
    s.caret = caret
    s.lastInputTime = os.clock()
    syncHiddenInput(s)
    invalidateRender()
end

function syncBusyState(s, busy)
    if not s then return end
    s.busy = busy and true or false
    if not s.busy then
        s.cancelFlag = false
        s.lastInputTime = os.clock()
    end
    invalidateRender()
end

textBox.Focused:Connect(onFocusGained)

track(textBox:GetPropertyChangedSignal("Text"):Connect(function()
    if not alive or not terminalFocused then return end
    local s = activeSession()
    if not s then return end
    if ime.composing then
        if suppressSync then return end
        -- 組字期間 Text 由空字串變成送出字串，代表 IME 已選字送出
        local committed = textBox.Text
        if committed ~= "" and utf8.len(committed) then
            endImeCompose(s, committed)
        end
        return
    end
    if suppressSync then return end
    local txt = textBox.Text
    if not utf8.len(txt) then txt = "" end
    local prev = s.input
    s.input = txt
    s.caret = caretFromCursor(txt, textBox.CursorPosition)
    s.lastInputTime = os.clock()
    s.autoFollow = true
    if win.termClearSelection then win.termClearSelection(s) end
    measureImeBase(txt)
    -- Deferred 訊號模式：程式設定文字時 Changed 會在 suppressSync 解除後才送達，
    -- 此時 txt 已與 s.input 相同，不可誤判為使用者輸入而清掉補全清單
    if txt ~= prev then
        s.completion = nil
    end
    invalidateRender()
end))

track(textBox:GetPropertyChangedSignal("TextBounds"):Connect(function()
    if not alive then return end
    local b = textBox.TextBounds
    if ime.composing then
        if b.X ~= ime.preeditW then
            ime.preeditW = b.X
            invalidateRender()
        end
        if textBox.Text == "" then
            if b.X > 0.5 then
                ime.hadWidth = true
            elseif ime.hadWidth and not suppressSync then
                -- 組字字串消失且沒有送出文字：取消組字，還原輸入
                local s = activeSession()
                if s then
                    endImeCompose(s, nil)
                else
                    ime.composing = false
                    resetImeBoxStyle()
                end
            end
        elseif utf8.len(textBox.Text) then
            ime.hadWidth = true
        end
        return
    end
    if suppressSync or not terminalFocused then return end
    local s = activeSession()
    if not s then return end
    -- 隱藏樣式（TextSize=1）下 preedit 會讓 TextBounds.X 超出基準寬度；
    -- 延後一個 Heartbeat 再確認，避開樣式切換或字型量測造成的瞬時抖動
    if textBox.Text == s.input and b.X > ime.baseX + 0.25 and not ime.checking then
        ime.checking = true
        task.defer(function()
            RunService.Heartbeat:Wait()
            ime.checking = false
            if not alive or ime.composing or not terminalFocused or suppressSync then return end
            local s2 = activeSession()
            if not s2 then return end
            if textBox.Text == s2.input and textBox.TextBounds.X > ime.baseX + 0.25 then
                startImeCompose(s2)
            end
        end)
    end
end))

track(textBox:GetPropertyChangedSignal("CursorPosition"):Connect(function()
    if suppressSync or ime.composing or not alive or not terminalFocused then return end
    local s = activeSession()
    if not s then return end
    local c = caretFromCursor(textBox.Text, textBox.CursorPosition)
    if c ~= s.caret then
        s.caret = c
        s.lastInputTime = os.clock()
        invalidateRender()
    end
end))

track(textBox:GetPropertyChangedSignal("SelectionStart"):Connect(function()
    if suppressSync or ime.composing or not alive or not terminalFocused then return end
    if not win then return end
    invalidateRender()
end))

local function handleEnter()
    local s = activeSession()
    if not s or win.closing then return end
    if s.busy then
        requestFocus()
        return
    end
    local rawInput = s.input
    local prompt = promptFor(s)
    s.autoFollow = true
    s.completion = nil
    if win.termClearSelection then win.termClearSelection(s) end
    suppressSync = true
    textBox.Text = ""
    textBox.CursorPosition = 1
    suppressSync = false
    measureImeBase("")
    if s.pending then
        local p = s.pending
        s.pending = nil
        s.input = ""
        s.caret = 0
        if p.anyKey then
            invalidateRender()
            requestFocus()
            return
        end
        addLine(s, (p.prompt or "") .. rawInput)
        if p.handler then p.handler(rawInput) end
        invalidateRender()
        requestFocus()
        return
    end
    s.input = ""
    s.caret = 0
    s.histIndex = 0
    s.histDraft = ""
    local trimmed = trim(rawInput)
    addLine(s, prompt .. rawInput)
    if trimmed ~= "" then
        s.history[#s.history + 1] = rawInput
    end
    local ok, cmdErr = pcall(runCommandLine, s, rawInput)
    if not ok then
        warn("[win11-cmd] command error: " .. tostring(cmdErr))
    end
    invalidateRender()
    requestFocus()
end

-- 系統剪貼簿：優先使用執行器提供的函式，找不到時回傳失敗而不報錯
-- 以 do 區塊隔離區域函式，避免主程式區域變數超過 200 個上限
do
local function findExecutorFunction(names)
    local envs = {}
    if type(getgenv) == "function" then
        local ok, g = pcall(getgenv)
        if ok and type(g) == "table" then envs[#envs + 1] = g end
    end
    if type(getfenv) == "function" then
        local ok, f = pcall(getfenv)
        if ok and type(f) == "table" then envs[#envs + 1] = f end
    end
    envs[#envs + 1] = _G
    for _, env in ipairs(envs) do
        for _, name in ipairs(names) do
            local ok, fn = pcall(function() return env[name] end)
            if ok and type(fn) == "function" then return fn end
        end
    end
    return nil
end

local clipboardWriteFn = findExecutorFunction({ "setclipboard", "toclipboard", "writeclipboard", "setClipboard", "copyToClipboard" })
local clipboardReadFn = findExecutorFunction({ "getclipboard", "readclipboard", "fromclipboard", "getClipboard", "getClipboardText" })

win.clipboardSet = function(text)
    if type(text) ~= "string" or not clipboardWriteFn then return false end
    local ok = pcall(clipboardWriteFn, text)
    return ok
end

win.clipboardGet = function()
    if not clipboardReadFn then return nil end
    local ok, res = pcall(clipboardReadFn)
    if ok and type(res) == "string" then return res end
    return nil
end

local function insertInputAtCaret(s, text)
    if not s or type(text) ~= "string" or text == "" then return false end
    if not utf8.len(text) then return false end
    text = text:gsub("\t", "    ")
    local totalChars = utf8CharCount(s.input)
    local caret = math.clamp(s.caret or totalChars, 0, totalChars)
    local bytePos = byteLenForCaret(s.input, caret)
    local newInput = s.input:sub(1, bytePos) .. text .. s.input:sub(bytePos + 1)
    s.autoFollow = true
    if win.termClearSelection then win.termClearSelection(s) end
    setInputText(s, newInput, caret + utf8CharCount(text))
    s.completion = nil
    s.lastInputTime = os.clock()
    requestFocus()
    return true
end

-- 多行貼上：第一行併入目前輸入後送出，其餘逐行排隊，等背景命令結束再執行下一行
local function pumpPasteQueue(s)
    if not alive or s._destroyed or s.pastePumping then return end
    s.pastePumping = true
    while alive and not win.closing and not s._destroyed do
        local queue = s._pasteQueue
        local hasLead = s._pasteLead
        if (not queue or #queue == 0) and not hasLead then break end
        if s.busy then
            RunService.Heartbeat:Wait()
        elseif activeSession() ~= s then
            s._pasteQueue = nil
            s._pasteLead = nil
            break
        else
            if hasLead then
                s._pasteLead = nil
                if s.pending and s.pending.anyKey then s.pending = nil end
                handleEnter()
            else
                local line = table.remove(queue, 1)
                if line == nil then break end
                if s.pending and s.pending.anyKey then s.pending = nil end
                setInputText(s, line, utf8CharCount(line))
                handleEnter()
            end
            RunService.Heartbeat:Wait()
        end
    end
    s.pastePumping = false
    s._pasteQueue = nil
    s._pasteLead = nil
end

win.pasteClipboard = function(s)
    if not s or win.closing or win.minimized then return false end
    local text = win.clipboardGet()
    if type(text) ~= "string" or text == "" then return false end
    text = text:gsub("\r\n", "\n"):gsub("\r", "\n"):gsub("%z", "")
    if text == "" or not utf8.len(text) then return false end
    local lines = splitLines(text)
    if #lines == 0 then return false end
    if #lines == 1 then
        return insertInputAtCaret(s, lines[1])
    end
    local first = lines[1]:gsub("\t", "    ")
    if not insertInputAtCaret(s, first) then return false end
    local queue = {}
    for i = 2, #lines do
        queue[#queue + 1] = lines[i]:gsub("\t", "    ")
    end
    s._pasteQueue = queue
    s._pasteLead = true
    if not s.pastePumping then
        task.defer(function()
            pumpPasteQueue(s)
        end)
    end
    return true
end
end

local COMMAND_NAMES = {
    "assoc", "attrib", "call", "cd", "chdir", "chcp", "cls", "cmd", "color", "copy",
    "date", "del", "dir", "echo", "erase", "exit", "find", "findstr", "help",
    "md", "mkdir", "move", "path", "pause", "ping", "prompt", "rd", "rem",
    "ren", "rename", "rmdir", "set", "tasklist", "time", "title", "tree",
    "type", "ver", "vol", "whoami", "xcopy",
}

local function applyCompletion(s, reverse)
    local text = s.input
    local comp = s.completion
    if comp and comp.applied == text and #comp.list > 0 then
        local n = #comp.list
        comp.index = comp.index + (reverse and -1 or 1)
        if comp.index > n then comp.index = 1 elseif comp.index < 1 then comp.index = n end
        local full = comp.base .. comp.list[comp.index]
        comp.applied = full
        setInputText(s, full, utf8CharCount(full))
        return
    end
    -- 找出目前 token 的起點：引號內的空格不視為分隔
    local tokenStart = 0
    local inQuote = false
    for i = 1, #text do
        local ch = text:sub(i, i)
        if ch == '"' then
            inQuote = not inQuote
        elseif not inQuote and (ch == " " or ch == "\t") then
            tokenStart = i
        end
    end
    local base = text:sub(1, tokenStart)
    local rawToken = text:sub(tokenStart + 1)
    local wasQuoted = rawToken:find('"', 1, true) ~= nil
    local token = rawToken:gsub('"', "")
    local list = {}
    local seen = {}
    if base == "" and not token:find("[\\/]") then
        local lp = token:lower()
        for _, name in ipairs(COMMAND_NAMES) do
            if name:sub(1, #lp) == lp then
                seen[name] = true
                list[#list + 1] = name
            end
        end
    end
    local dirPart, namePart = token:match("^(.*[\\/])([^\\/]*)$")
    if not dirPart then
        dirPart, namePart = "", token
    end
    local node
    if dirPart == "" then
        node = fsapi.currentDir(s)
    else
        node = resolveNode(s, dirPart)
    end
    if node then
        local lp = namePart:lower()
        local entries = fsapi.children(node, true)
        table.sort(entries, function(a, b)
            return a.name:lower() < b.name:lower()
        end)
        for _, e in ipairs(entries) do
            if e.name:lower():sub(1, #lp) == lp then
                local val = (dirPart .. e.name):gsub('"', "")
                local isDir = fsapi.isContainer(e)
                local needsQuote = wasQuoted or val:find(" ", 1, true) ~= nil
                local disp
                if needsQuote then
                    disp = '"' .. val .. '"'
                else
                    disp = val
                end
                if isDir then disp = disp .. "\\" end
                if not seen[disp] then
                    seen[disp] = true
                    list[#list + 1] = disp
                end
            end
        end
    end
    if #list == 0 then return end
    table.sort(list, function(a, b)
        local la, lb = a:lower(), b:lower()
        if la == lb then return a < b end
        return la < lb
    end)
    s.completion = { base = base, list = list, index = 1, applied = base .. list[1] }
    local full = base .. list[1]
    setInputText(s, full, utf8CharCount(full))
end

local function navigateHistory(s, dir)
    if s.busy or s.pending then return end
    local n = #s.history
    if n == 0 then return end
    if dir < 0 then
        if s.histIndex == 0 then s.histDraft = s.input end
        if s.histIndex < n then
            s.histIndex = s.histIndex + 1
            local text = s.history[n - s.histIndex + 1]
            setInputText(s, text, utf8CharCount(text))
        end
    else
        if s.histIndex > 0 then
            s.histIndex = s.histIndex - 1
            local text
            if s.histIndex == 0 then
                text = s.histDraft or ""
            else
                text = s.history[n - s.histIndex + 1]
            end
            setInputText(s, text, utf8CharCount(text))
        end
    end
end

local function handleCtrlC()
    local s = activeSession()
    if not s or win.closing or win.minimized then return end
    if s.busy then
        s.cancelFlag = true
        return
    end
    local lineText
    if s.pending and s.pending.anyKey then
        lineText = "^C"
    elseif s.pending and s.pending.prompt then
        lineText = s.pending.prompt .. s.input .. "^C"
    else
        lineText = promptFor(s) .. s.input .. "^C"
    end
    addLine(s, lineText)
    s.pending = nil
    s.completion = nil
    s.autoFollow = true
    if win.termClearSelection then win.termClearSelection(s) end
    s.input = ""
    s.caret = 0
    suppressSync = true
    textBox.Text = ""
    textBox.CursorPosition = 1
    suppressSync = false
    measureImeBase("")
    invalidateRender()
    requestFocus()
end

track(textBox.FocusLost:Connect(function(enterPressed)
    if not alive then return end
    local s = activeSession()
    local wasComposing = ime.composing
    if wasComposing then
        -- 失焦時若已有送出字串先吸收，否則取消組字並還原輸入
        local pendingText = textBox.Text
        if s and pendingText ~= "" and utf8.len(pendingText) then
            endImeCompose(s, pendingText)
        elseif s then
            endImeCompose(s, nil)
        else
            ime.composing = false
            ime.hadWidth = false
            ime.preeditW = 0
            resetImeBoxStyle()
        end
    end
    terminalFocused = false
    wantFocus = false
    if enterPressed and not wasComposing and not win.closing and not win.minimized then
        handleEnter()
    else
        invalidateRender()
        -- 組字期間的 Enter 只結束組字，不執行命令；重新取得焦點等待下一次 Enter
        if wasComposing and enterPressed and not win.closing and not win.minimized then
            requestFocus()
        end
    end
end))

textBox.InputBegan:Connect(function(input)
    if not alive or win.closing or win.minimized then return end
    local ut = input.UserInputType
    if ut == Enum.UserInputType.MouseButton1 or ut == Enum.UserInputType.Touch then
        if menuOpen then closeMenu() end
        wantFocus = true
    end
end)

track(UserInputService.InputBegan:Connect(function(input)
    if not alive or win.closing then return end
    local ut = input.UserInputType
    local key = input.KeyCode
    if ut == Enum.UserInputType.MouseButton1 or ut == Enum.UserInputType.Touch then
        local m = mouseDesign()
        if menuOpen or win.settingsOpen then
            win.clickBlockedAt = os.clock()
        end
        if menuOpen then
            local mx = win.x + (win.plusX or 253)
            local my = win.y + 44
            local insideMenu = m.X >= mx and m.X <= mx + MENU_W and m.Y >= my and m.Y <= my + MENU_H
            local cx = win.x + (win.chevX or 286)
            local cy = win.y + 8
            local onChev = m.X >= cx and m.X <= cx + 28 and m.Y >= cy and m.Y <= cy + 32
            if not insideMenu and not onChev then
                closeMenu()
            end
        end
        if win.settingsOpen then
            local cx = win.x + win.w / 2
            local cy = win.y + win.h / 2
            local inside = m.X >= cx - 210 and m.X <= cx + 210 and m.Y >= cy - 114 and m.Y <= cy + 114
            if not inside then
                hideSettings()
            end
        end
        return
    end
    if win.minimized then return end
    if key == Enum.KeyCode.Escape then
        if menuOpen then
            closeMenu()
            requestFocus()
        elseif win.settingsOpen then
            hideSettings()
        elseif win.termHasSelection and win.termHasSelection(activeSession()) then
            win.termClearSelection(activeSession())
            -- Roblox TextBox 遇 Esc 會原生釋放焦點，取消選取後重新取回焦點
            requestFocus()
        end
        return
    end
    if menuOpen and ut == Enum.UserInputType.Keyboard then
        -- 下拉選單開啟時按任意鍵：關閉選單並把焦點帶回終端機
        closeMenu()
        requestFocus()
        return
    end
    if not terminalFocused then return end
    if ime.composing then return end
    local s = activeSession()
    if not s then return end
    local ctrl = UserInputService:IsKeyDown(Enum.KeyCode.LeftControl) or UserInputService:IsKeyDown(Enum.KeyCode.RightControl)
    if ctrl and key == Enum.KeyCode.C then
        if win.termHasSelection and win.termHasSelection(s) then
            local copied = win.termCopySelection and win.termCopySelection(s)
            if win.termClearSelection then win.termClearSelection(s) end
            if copied and copied ~= "" and win.clipboardSet then
                -- 延後寫入剪貼簿，避免被隱藏 TextBox 的原生 Ctrl+C 處理覆蓋
                task.defer(function()
                    if alive and win.clipboardSet then win.clipboardSet(copied) end
                end)
            end
            requestFocus()
            return
        end
        handleCtrlC()
        return
    end
    -- pause：任何按鍵都會繼續（Enter 走 FocusLost 的 handleEnter 路徑）
    if s.pending and s.pending.anyKey and ut == Enum.UserInputType.Keyboard
        and key ~= Enum.KeyCode.Unknown and key ~= Enum.KeyCode.Return and key ~= Enum.KeyCode.KeypadEnter then
        s.pending = nil
        s.input = ""
        s.caret = 0
        s.autoFollow = true
        invalidateRender()
        task.defer(function()
            RunService.Heartbeat:Wait()
            if alive and activeSession() == s and textBox.Text ~= "" then
                suppressSync = true
                textBox.Text = ""
                textBox.CursorPosition = 1
                suppressSync = false
                measureImeBase("")
                s.input = ""
                s.caret = 0
                invalidateRender()
            end
            if alive and activeSession() == s then
                requestFocus()
            end
        end)
        return
    end
    if key == Enum.KeyCode.Up then
        task.defer(function()
            if terminalFocused and not ime.composing and activeSession() == s then navigateHistory(s, -1) end
        end)
    elseif key == Enum.KeyCode.Down then
        task.defer(function()
            if terminalFocused and not ime.composing and activeSession() == s then navigateHistory(s, 1) end
        end)
    elseif key == Enum.KeyCode.Tab then
        task.defer(function()
            if terminalFocused and not ime.composing and activeSession() == s and not s.busy and not s.pending then
                applyCompletion(s, ctrl)
            end
        end)
    end
end))

end

--==========================================================================
-- 終端機渲染
--==========================================================================
do
local GLYPH_DY = -2
-- 圖集格線參數（與 tools/gen-font-atlas.ps1 一致）
local N_COLS, N_PX, N_PY, N_TW = 26, 12, 20, 11
local W_COLS, W_PX, W_PY, W_TW = 52, 19, 20, 18
-- 圖集由 tools/gen-font-atlas.ps1 掃描本檔執行期字串自動產生；新增/移除字元後重跑腳本，
-- 再把 tools/font-atlas-map.lua.txt 的 ATLAS_NARROW / ATLAS_WIDE 貼回下方兩行
-- atlas_narrow.png: 312x80（12x20 格、每格 11x19、26 欄）
-- atlas_wide.png:   988x200（19x20 格、每格 18x19、52 欄）
local ATLAS_NARROW = { [183]=95, [215]=96, [8593]=97, [8595]=98, [9472]=99, [9474]=100, [9492]=101, [9500]=102 }
local ATLAS_WIDE = { [12289]=0, [12290]=1, [19968]=2, [19977]=3, [19978]=4, [19979]=5, [19981]=6, [19988]=7, [20006]=8, [20013]=9, [20018]=10, [20027]=11, [20037]=12, [20043]=13, [20057]=14, [20063]=15, [20102]=16, [20108]=17, [20114]=18, [20116]=19, [20123]=20, [20142]=21, [20171]=22, [20195]=23, [20196]=24, [20197]=25, [20214]=26, [20219]=27, [20221]=28, [20282]=29, [20295]=30, [20301]=31, [20316]=32, [20351]=33, [20358]=34, [20363]=35, [20379]=36, [20462]=37, [20491]=38, [20505]=39, [20540]=40, [20572]=41, [20633]=42, [20659]=43, [20677]=44, [20687]=45, [20786]=46, [20801]=47, [20803]=48, [20805]=49, [20808]=50, [20837]=51, [20839]=52, [20840]=53, [20841]=54, [20844]=55, [20845]=56, [20849]=57, [20854]=58, [20855]=59, [20874]=60, [20877]=61, [20986]=62, [20998]=63, [20999]=64, [21015]=65, [21029]=66, [21034]=67, [21040]=68, [21046]=69, [21063]=70, [21069]=71, [21103]=72, [21106]=73, [21151]=74, [21152]=75, [21205]=76, [21209]=77, [21253]=78, [21270]=79, [21271]=80, [21312]=81, [21313]=82, [21320]=83, [21345]=84, [21360]=85, [21407]=86, [21443]=87, [21453]=88, [21462]=89, [21478]=90, [21482]=91, [21483]=92, [21487]=93, [21488]=94, [21490]=95, [21491]=96, [21496]=97, [21508]=98, [21516]=99, [21517]=100, [21521]=101, [21542]=102, [21578]=103, [21628]=104, [21629]=105, [21644]=106, [21697]=107, [21830]=108, [21855]=109, [21934]=110, [21966]=111, [22039]=112, [22120]=113, [22196]=114, [22235]=115, [22238]=116, [22240]=117, [22266]=118, [22294]=119, [22312]=120, [22320]=121, [22336]=122, [22343]=123, [22411]=124, [22495]=125, [22519]=126, [22577]=127, [22635]=128, [22659]=129, [22739]=130, [22750]=131, [22806]=132, [22810]=133, [22823]=134, [22826]=135, [22833]=136, [22914]=137, [22987]=138, [23186]=139, [23376]=140, [23383]=141, [23384]=142, [23427]=143, [23433]=144, [23450]=145, [23478]=146, [23481]=147, [23526]=148, [23531]=149, [23553]=150, [23559]=151, [23563]=152, [23565]=153, [23567]=154, [23614]=155, [23652]=156, [23660]=157, [24037]=158, [24040]=159, [24050]=160, [24149]=161, [24179]=162, [24180]=163, [24207]=164, [24213]=165, [24230]=166, [24235]=167, [24314]=168, [24335]=169, [24341]=170, [24375]=171, [24418]=172, [24425]=173, [24433]=174, [24448]=175, [24460]=176, [24465]=177, [24478]=178, [24489]=179, [24515]=180, [24555]=181, [24615]=182, [24687]=183, [24744]=184, [24847]=185, [24907]=186, [25014]=187, [25033]=188, [25080]=189, [25104]=190, [25110]=191, [25139]=192, [25152]=193, [25209]=194, [25214]=195, [25289]=196, [25298]=197, [25302]=198, [25324]=199, [25351]=200, [25353]=201, [25448]=202, [25458]=203, [25463]=204, [25490]=205, [25511]=206, [25552]=207, [25563]=208, [25588]=209, [25613]=210, [25628]=211, [25793]=212, [25799]=213, [25802]=214, [25805]=215, [25818]=216, [25836]=217, [25844]=218, [25903]=219, [25910]=220, [25913]=221, [25928]=222, [25955]=223, [25972]=224, [25976]=225, [25991]=226, [26009]=227, [26032]=228, [26039]=229, [26041]=230, [26044]=231, [26071]=232, [26082]=233, [26085]=234, [26126]=235, [26144]=236, [26159]=237, [26178]=238, [26223]=239, [26283]=240, [26355]=241, [26356]=242, [26368]=243, [26371]=244, [26376]=245, [26377]=246, [26381]=247, [26399]=248, [26410]=249, [26412]=250, [26463]=251, [26512]=252, [26524]=253, [26576]=254, [26597]=255, [26681]=256, [26684]=257, [26696]=258, [26781]=259, [26820]=260, [26989]=261, [27083]=262, [27161]=263, [27169]=264, [27193]=265, [27231]=266, [27284]=267, [27298]=268, [27396]=269, [27425]=270, [27490]=271, [27491]=272, [27492]=273, [27511]=274, [27573]=275, [27580]=276, [27599]=277, [27604]=278, [27627]=279, [27704]=280, [27714]=281, [27794]=282, [27861]=283, [28040]=284, [28129]=285, [28145]=286, [28165]=287, [28204]=288, [28216]=289, [28304]=290, [28369]=291, [28414]=292, [28771]=293, [28784]=294, [28858]=295, [28961]=296, [28966]=297, [28982]=298, [29031]=299, [29197]=300, [29256]=301, [29273]=302, [29305]=303, [29376]=304, [29544]=305, [29702]=306, [29872]=307, [29983]=308, [29986]=309, [29992]=310, [30001]=311, [30041]=312, [30064]=313, [30070]=314, [30331]=315, [30333]=316, [30340]=317, [30435]=318, [30446]=319, [30452]=320, [30456]=321, [30475]=322, [30879]=323, [30906]=324, [30908]=325, [30913]=326, [31034]=327, [31186]=328, [31227]=329, [31243]=330, [31281]=331, [31354]=332, [31383]=333, [31435]=334, [31449]=335, [31471]=336, [31526]=337, [31532]=338, [31561]=339, [31639]=340, [31680]=341, [31684]=342, [31844]=343, [31895]=344, [31995]=345, [32004]=346, [32005]=347, [32043]=348, [32048]=349, [32068]=350, [32080]=351, [32113]=352, [32147]=353, [32160]=354, [32178]=355, [32218]=356, [32227]=357, [32232]=358, [32233]=359, [32302]=360, [32317]=361, [32362]=362, [32380]=363, [32396]=364, [32617]=365, [32622]=366, [32676]=367, [32681]=368, [32773]=369, [32780]=370, [32879]=371, [32972]=372, [33021]=373, [33126]=374, [33258]=375, [33287]=376, [33391]=377, [33394]=378, [33509]=379, [34253]=380, [34389]=381, [34395]=382, [34399]=383, [34722]=384, [34892]=385, [34909]=386, [34920]=387, [34987]=388, [35036]=389, [35037]=390, [35069]=391, [35079]=392, [35201]=393, [35206]=394, [35222]=395, [35261]=396, [35299]=397, [35330]=398, [35336]=399, [35338]=400, [35352]=401, [35373]=402, [35377]=403, [35380]=404, [35387]=405, [35430]=406, [35443]=407, [35486]=408, [35498]=409, [35519]=410, [35531]=411, [35672]=412, [35695]=413, [35712]=414, [35722]=415, [36028]=416, [36039]=417, [36335]=418, [36493]=419, [36523]=420, [36600]=421, [36611]=422, [36617]=423, [36650]=424, [36655]=425, [36664]=426, [36681]=427, [36865]=428, [36880]=429, [36890]=430, [36896]=431, [36899]=432, [36913]=433, [36914]=434, [36926]=435, [36942]=436, [36947]=437, [36948]=438, [36960]=439, [36974]=440, [36984]=441, [36986]=442, [36996]=443, [37002]=444, [37096]=445, [37197]=446, [37325]=447, [37327]=448, [37636]=449, [37749]=450, [38263]=451, [38275]=452, [38281]=453, [38283]=454, [38291]=455, [38296]=456, [38321]=457, [38364]=458, [38450]=459, [38480]=460, [38500]=461, [38542]=462, [38598]=463, [38617]=464, [38651]=465, [38656]=466, [38754]=467, [38860]=468, [38899]=469, [38911]=470, [38913]=471, [38917]=472, [38928]=473, [38957]=474, [38988]=475, [39006]=476, [39023]=477, [39080]=478, [39493]=479, [39636]=480, [39640]=481, [39686]=482, [40643]=483, [40657]=484, [40670]=485, [40736]=486, [40778]=487, [65288]=488, [65289]=489, [65292]=490, [65295]=491, [65306]=492 }
local atlasNarrow, atlasWide = ATLAS.narrow, ATLAS.wide
local useAtlas = atlasNarrow ~= nil and atlasWide ~= nil

local function wrapChars(text, cols, caretCharPos)
    local chars = toChars(text)
    local segments = {}
    local cur = {}
    local w = 0
    local caretSeg, caretCol = 1, 0
    for idx = 0, #chars do
        if caretCharPos and idx == caretCharPos then
            if w >= cols then
                segments[#segments + 1] = cur
                cur = {}
                w = 0
            end
            cur[#cur + 1] = { marker = true, w = 0 }
            caretSeg = #segments + 1
            caretCol = w
        end
        if idx < #chars then
            local c = chars[idx + 1]
            local cw = isWide(c.code) and 2 or 1
            if w + cw > cols then
                local movedMarker = false
                if #cur > 0 and cur[#cur].marker then
                    table.remove(cur)
                    movedMarker = true
                end
                segments[#segments + 1] = cur
                cur = {}
                w = 0
                if movedMarker then
                    cur[#cur + 1] = { marker = true, w = 0 }
                    caretSeg = #segments + 1
                    caretCol = 0
                end
            end
            cur[#cur + 1] = { ch = c.ch, code = c.code, w = cw }
            w = w + cw
        end
    end
    segments[#segments + 1] = cur
    return segments, caretSeg, caretCol
end

-- 歷史列快速折行：只切字串片段，不逐字建立 cell 表；
-- 可見列實際要渲染時才由 cellsForSegment 延遲產生並快取在片段上
local function wrapText(text, cols)
    if cols < 1 then cols = 1 end
    local segs = {}
    local n = #text
    if text:find("[\128-\255]") == nil then
        if n == 0 then
            segs[1] = { text = "", ascii = true }
            return segs
        end
        local i = 1
        while i <= n do
            local stop = i + cols - 1
            if stop > n then stop = n end
            segs[#segs + 1] = { text = text:sub(i, stop), ascii = true }
            i = i + cols
        end
        return segs
    end
    local utf8ok = utf8.len(text) ~= nil
    local i = 1
    local start = 1
    local w = 0
    while i <= n do
        local code, len
        if utf8ok then
            code = utf8.codepoint(text, i)
            len = charLen(code)
        else
            code = text:byte(i)
            len = 1
        end
        local cw = isWide(code) and 2 or 1
        if w + cw > cols then
            segs[#segs + 1] = { text = text:sub(start, i - 1), utf8 = utf8ok, raw = not utf8ok }
            start = i
            w = 0
        end
        w = w + cw
        i = i + len
    end
    segs[#segs + 1] = { text = text:sub(start, n), utf8 = utf8ok, raw = not utf8ok }
    return segs
end

local function cellsForSegment(seg)
    local cells = seg.cells
    if cells then return cells end
    cells = {}
    local text = seg.text or ""
    local n = #text
    if seg.ascii then
        for i = 1, n do
            local code = text:byte(i)
            cells[i] = { ch = string.char(code), code = code, w = 1 }
        end
    elseif seg.utf8 then
        local idx = 0
        for _, code in utf8.codes(text) do
            idx = idx + 1
            cells[idx] = { ch = utf8.char(code), code = code, w = isWide(code) and 2 or 1 }
        end
    else
        for i = 1, n do
            local code = text:byte(i)
            cells[i] = { ch = text:sub(i, i), code = code, w = 1 }
        end
    end
    seg.cells = cells
    return cells
end

local poolCount = 0
local glyphCount = 0
local glyphPool = {}
local glyphState = {}
local labelState = {}

local function applyCursorVisual()
    local s = activeSession()
    if not alive or not s or not cursorState.visible then
        cursorFrame.Visible = false
        return
    end
    if ime.composing then
        -- 組字期間由原生 TextBox  caret 顯示游標，隱藏自繪游標避免雙游標
        cursorFrame.Visible = false
        return
    end
    if not terminalFocused then
        cursorFrame.Visible = true
        cursorFrame.Position = UDim2.fromOffset(cursorState.x, cursorState.y)
        cursorFrame.Size = UDim2.fromOffset(CELL_W, ROW_H)
        cursorFrame.BackgroundTransparency = 1
        cursorStroke.Enabled = true
        cursorStroke.Color = s.fg or C.cursor
        return
    end
    local now = os.clock()
    local since = now - (s.lastInputTime or 0)
    local on
    if since < 0.45 then
        on = true
    else
        on = (math.floor((since - 0.45) / 0.53) % 2) == 0
    end
    cursorFrame.Position = UDim2.fromOffset(cursorState.x, cursorState.y)
    cursorFrame.Size = UDim2.fromOffset(1, ROW_H)
    cursorFrame.BackgroundColor3 = s.fg or C.cursor
    cursorFrame.BackgroundTransparency = 0
    cursorStroke.Enabled = false
    cursorFrame.Visible = on
end

local function acquireLabel()
    poolCount = poolCount + 1
    local lb = pool[poolCount]
    if not lb then
        lb = label({
            Parent = body,
            Position = UDim2.fromOffset(0, 0),
            Size = UDim2.fromOffset(CELL_W, ROW_H),
            Text = "",
            TextSize = TEXT_SIZE,
            FontFace = FONT_MONO,
            TextColor3 = C.fg,
            TextXAlignment = Enum.TextXAlignment.Left,
            TextYAlignment = Enum.TextYAlignment.Top,
            ZIndex = 5,
            Visible = false,
        })
        pool[poolCount] = lb
    end
    local st = labelState[poolCount]
    if not st then
        st = { visible = false }
        labelState[poolCount] = st
    end
    if not st.visible then
        lb.Visible = true
        st.visible = true
    end
    return lb, st
end

local function acquireGlyph()
    glyphCount = glyphCount + 1
    local gl = glyphPool[glyphCount]
    if not gl then
        gl = new("ImageLabel", {
            Parent = body,
            Position = UDim2.fromOffset(0, 0),
            Size = UDim2.fromOffset(N_TW, ROW_H),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            ScaleType = Enum.ScaleType.Crop,
            ImageRectOffset = Vector2.new(0, 0),
            ImageRectSize = Vector2.new(N_TW, ROW_H),
            ImageColor3 = C.fg,
            ZIndex = 5,
            Visible = false,
        })
        glyphPool[glyphCount] = gl
    end
    local st = glyphState[glyphCount]
    if not st then
        st = { visible = false }
        glyphState[glyphCount] = st
    end
    if not st.visible then
        gl.Visible = true
        st.visible = true
    end
    return gl, st
end

--==========================================================================
-- 文字選取高亮與自繪捲軸
--==========================================================================
-- 以閉包隔離實作區域變數，主區塊僅保留 termUI 一個區域變數
local termUI = (function()
-- 捲軸（WinUI 3 ScrollBar_themeresources + Terminal TermControl ForkedScrollbarTemplate）
local SB_SIZE = 16
local SB_TRACK_TOP = 16
local SB_MIN_EXPANDED = 24
local SB_MIN_RESTING = 24
local SB_EXPAND_TIME = 0.167
local SB_FADE_TIME = 0.083
local SB_REPEAT_INTERVAL = 0.05
local SB_THUMB_ALPHA = 0x8B / 255
-- 拇指填色依 WinUI 視覺狀態離散切換：靜止＝白 #8BFFFFFF、展開＝實心 #9E9E9E
local SB_THUMB_REST_COLOR = Color3.fromRGB(255, 255, 255)
local SB_THUMB_EXPANDED_COLOR = Color3.fromRGB(159, 159, 159)
local SB_ARROW_ALPHA = 0x8B / 255
local SB_ARROW_HOVER_ALPHA = 0xC5 / 255
local SB_BTN_HOVER_ALPHA = 0x0F / 255
local SB_BTN_PRESS_ALPHA = 0x8B / 255
local SB_CORNER_W = { 16, 16, 15, 15, 15, 14, 14, 12, 9, 7 }
local SB_BOTTOM_W = { 16, 16, 16, 16, 16, 16, 16, 16, 15, 15, 15, 14, 14, 12, 9, 7 }
local selPool = {}
local selPoolVisible = 0
local sbHover = false
local sbDragging = nil
local selDragging = nil
local sbBtnHover = nil
local sbArrow = nil
local sbExpandTarget = 0
local sbExpandCur = 0
local sbTrackCur = 0
local sbAnimActive = false
local sbAnimStart = 0
local sbExpandFrom, sbExpandTo = 0, 0
local sbTrackFrom, sbTrackTo = 0, 0
local sbTrackVisible = false
local sbLayoutW, sbLayoutH = -1, -1

local sbAssets = {}
do
    local function sbAsset(name)
        return getAssetUrl(name)
    end
    sbAssets.noise = sbAsset("acrylic_noise.png")
    sbAssets.caretUp = sbAsset("caret_up.png")
    sbAssets.caretDown = sbAsset("caret_down.png")
end

local sbRoot = frame({
    Parent = body,
    Position = UDim2.fromOffset(0, 0),
    Size = UDim2.fromOffset(SB_SIZE, 100),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    ClipsDescendants = false,
    ZIndex = 24,
    Visible = false,
    Active = false,
})

-- 軌道底色（RGB44 不透明）＋底角 10 列裁切（與視窗右下圓角同寬度）
local sbTrackParts = {}
local sbTrackMain = frame({
    Parent = sbRoot,
    Position = UDim2.fromOffset(0, 0),
    Size = UDim2.fromOffset(SB_SIZE, 1),
    BackgroundColor3 = Color3.fromRGB(44, 44, 44),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    ZIndex = 24,
    Visible = false,
    Active = false,
})
sbTrackParts[#sbTrackParts + 1] = sbTrackMain
for r = 1, 10 do
    local part = frame({
        Parent = sbRoot,
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.fromOffset(SB_CORNER_W[r], 1),
        BackgroundColor3 = Color3.fromRGB(44, 44, 44),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ZIndex = 24,
        Visible = false,
        Active = false,
    })
    sbTrackParts[#sbTrackParts + 1] = part
end

-- 壓克力雜訊（64×64 平鋪）：主區一塊＋底角 10 列以裁切框保持全域平鋪相位
local sbNoiseLabels = {}
local sbNoiseMain = nil
if sbAssets.noise ~= "" then
    sbNoiseMain = new("ImageLabel", {
        Parent = sbRoot,
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.fromOffset(SB_SIZE, 1),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Image = sbAssets.noise,
        ImageTransparency = 1,
        ScaleType = Enum.ScaleType.Tile,
        TileSize = UDim2.fromOffset(64, 64),
        ZIndex = 25,
        Visible = false,
    })
    sbNoiseLabels[#sbNoiseLabels + 1] = sbNoiseMain
    for r = 1, 10 do
        local clip = frame({
            Parent = sbRoot,
            Position = UDim2.fromOffset(0, 0),
            Size = UDim2.fromOffset(SB_CORNER_W[r], 1),
            ClipsDescendants = true,
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            ZIndex = 25,
            Visible = false,
            Active = false,
        })
        local lbl = new("ImageLabel", {
            Parent = clip,
            Position = UDim2.fromOffset(0, 0),
            Size = UDim2.fromOffset(SB_SIZE, 1),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            Image = sbAssets.noise,
            ImageTransparency = 1,
            ScaleType = Enum.ScaleType.Tile,
            TileSize = UDim2.fromOffset(64, 64),
            ZIndex = 25,
        })
        sbNoiseLabels[#sbNoiseLabels + 1] = lbl
    end
end

-- 上鈕底色（16×16）＋下鈕底色（16 列，依底角寬度裁切）
local sbTopBg = frame({
    Parent = sbRoot,
    Position = UDim2.fromOffset(0, 0),
    Size = UDim2.fromOffset(SB_SIZE, SB_SIZE),
    BackgroundColor3 = Color3.fromRGB(255, 255, 255),
    BackgroundTransparency = 1,
    BorderSizePixel = 0,
    ZIndex = 26,
    Visible = false,
    Active = false,
})
local sbBottomBgParts = {}
do
    local main = frame({
        Parent = sbRoot,
        Position = UDim2.fromOffset(0, 0),
        Size = UDim2.fromOffset(SB_SIZE, 8),
        BackgroundColor3 = Color3.fromRGB(255, 255, 255),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        ZIndex = 26,
        Visible = false,
        Active = false,
    })
    sbBottomBgParts[#sbBottomBgParts + 1] = main
    for j = 1, 8 do
        local part = frame({
            Parent = sbRoot,
            Position = UDim2.fromOffset(0, 0),
            Size = UDim2.fromOffset(SB_BOTTOM_W[8 + j], 1),
            BackgroundColor3 = Color3.fromRGB(255, 255, 255),
            BackgroundTransparency = 1,
            BorderSizePixel = 0,
            ZIndex = 26,
            Visible = false,
            Active = false,
        })
        sbBottomBgParts[#sbBottomBgParts + 1] = part
    end
end

-- 上下箭頭：16×16 圖示（caret_up / caret_down），按下時 UIScale 0.875
local function makeSbArrow(image, isDown)
    local img = new("ImageLabel", {
        Parent = sbRoot,
        AnchorPoint = Vector2.new(0.5, 0.5),
        Position = UDim2.fromOffset(SB_SIZE / 2, isDown and 0 or (SB_SIZE / 2)),
        Size = UDim2.fromOffset(SB_SIZE, SB_SIZE),
        BackgroundTransparency = 1,
        BorderSizePixel = 0,
        Image = image,
        ImageTransparency = 1 - SB_ARROW_ALPHA,
        ZIndex = 27,
        Visible = false,
    })
    local scale = new("UIScale", { Parent = img, Scale = 1 })
    return img, scale
end
local sbArrowUp, sbArrowUpScale = makeSbArrow(sbAssets.caretUp, false)
local sbArrowDown, sbArrowDownScale = makeSbArrow(sbAssets.caretDown, true)

-- 拇指：靜止為 2px 白 @0x8B（根 x=9..10、中心 10）；展開為 10px 實心 #9E9E9E（根 x=3..12、中心 8）
local scrollThumb = frame({
    Parent = sbRoot,
    Position = UDim2.fromOffset(9, SB_TRACK_TOP),
    Size = UDim2.fromOffset(2, SB_MIN_RESTING),
    BackgroundColor3 = SB_THUMB_REST_COLOR,
    BackgroundTransparency = 1 - SB_THUMB_ALPHA,
    BorderSizePixel = 0,
    ZIndex = 28,
    Visible = false,
    Active = false,
}, { new("UICorner", { CornerRadius = UDim.new(0, 1) }) })
local scrollCorner = scrollThumb:FindFirstChildOfClass("UICorner")

local function getCellsForRow(seg)
    if seg.text ~= nil then return cellsForSegment(seg) end
    return seg
end

local function normalizeSelection(s)
    local sel = s and s.selection
    if not sel then return nil end
    local ar, ac, fr, fc = sel.anchorRow, sel.anchorCol, sel.focusRow, sel.focusCol
    if ar > fr or (ar == fr and ac > fc) then
        ar, fr = fr, ar
        ac, fc = fc, ac
    end
    return ar, ac, fr, fc
end

local function expandRowSelection(seg, c0, c1, cols)
    local cells = getCellsForRow(seg)
    local col = 0
    local out0, out1 = c0, c1
    for _, cell in ipairs(cells) do
        if not cell.marker then
            local cw = cell.w or 1
            if cw > 1 then
                local a, b = col, col + cw - 1
                if a <= out0 and b >= out0 then out0 = a end
                if a <= out1 and b >= out1 then out1 = b end
            end
            col = col + cw
        end
    end
    if out0 < 0 then out0 = 0 end
    if out1 > cols - 1 then out1 = cols - 1 end
    return out0, out1
end

local function refreshSelectionOverlay(s)
    s = s or activeSession()
    local used = 0
    if s then
        local cols = s._cols or colCount()
        local sel = s.selection
        if sel and (sel.cols ~= cols or sel.linesRef ~= s.lines or sel.trimVersion ~= (s._trimVersion or 0)) then
            s.selection = nil
            sel = nil
        end
        local vrows = s._vrows
        local total = s._totalRows or 0
        if sel and vrows and total > 0 then
            local sr, sc, er, ec = normalizeSelection(s)
            sr = math.clamp(sr, 1, total)
            er = math.clamp(er, 1, total)
            if sr > er then sr, er = er, sr end
            local rows = s._rows or rowCount()
            local firstRow = s._firstRow or 1
            local bg = s.bg or C.bg
            local lightBg = (bg.R * 0.299 + bg.G * 0.587 + bg.B * 0.114) > 0.5
            local selColor = lightBg and Color3.fromRGB(0, 0, 0) or Color3.fromRGB(255, 255, 255)
            local selTrans = lightBg and 0.65 or 0.72
            local function drawRect(x, y, w, h)
                used = used + 1
                local f = selPool[used]
                if not f then
                    f = frame({
                        Parent = body,
                        Position = UDim2.fromOffset(0, 0),
                        Size = UDim2.fromOffset(0, 0),
                        BackgroundColor3 = selColor,
                        BackgroundTransparency = selTrans,
                        BorderSizePixel = 0,
                        ZIndex = 4,
                        Visible = true,
                        Active = false,
                    })
                    selPool[used] = f
                else
                    if not f.Visible then f.Visible = true end
                    if f.BackgroundColor3 ~= selColor then f.BackgroundColor3 = selColor end
                    if f.BackgroundTransparency ~= selTrans then f.BackgroundTransparency = selTrans end
                end
                f.Position = UDim2.fromOffset(x, y)
                f.Size = UDim2.fromOffset(w, h)
            end
            for d = 0, rows - 1 do
                local vr = firstRow + d
                if vr >= sr and vr <= er then
                    local seg = vrows[vr]
                    if seg then
                        local c0 = (vr == sr) and sc or 0
                        local c1 = (vr == er) and ec or (cols - 1)
                        c0 = math.clamp(c0, 0, cols - 1)
                        c1 = math.clamp(c1, 0, cols - 1)
                        if c0 <= c1 then
                            if not (vr > sr and vr < er) then
                                c0, c1 = expandRowSelection(seg, c0, c1, cols)
                            end
                            if c0 <= c1 then
                                drawRect(PAD_L + c0 * CELL_W, PAD_T + d * ROW_H, (c1 - c0 + 1) * CELL_W, ROW_H)
                            end
                        end
                    end
                end
            end
        end
    end
    for i = used + 1, selPoolVisible do
        local f = selPool[i]
        if f and f.Visible then f.Visible = false end
    end
    selPoolVisible = used
end

win.termHasSelection = function(s)
    s = s or activeSession()
    return s ~= nil and s.selection ~= nil
end

win.termClearSelection = function(s)
    if not s then s = activeSession() end
    if s and s.selection then
        s.selection = nil
        if s == activeSession() then refreshSelectionOverlay(s) end
    end
end

win.termCopySelection = function(s)
    s = s or activeSession()
    if not s or not s.selection or not s._vrows then return nil end
    local cols = s._cols or colCount()
    local vrows = s._vrows
    local total = #vrows
    if total == 0 then return nil end
    local sr, sc, er, ec = normalizeSelection(s)
    sr = math.clamp(sr, 1, total)
    er = math.clamp(er, 1, total)
    if sr > er then return nil end
    local out = {}
    for r = sr, er do
        local seg = vrows[r]
        local c0 = (r == sr) and sc or 0
        local c1 = (r == er) and ec or (cols - 1)
        c0 = math.clamp(c0, 0, cols - 1)
        c1 = math.clamp(c1, 0, cols - 1)
        local lineOut = {}
        if seg and c0 <= c1 then
            local cells = getCellsForRow(seg)
            local col = 0
            for _, cell in ipairs(cells) do
                if not cell.marker then
                    local cw = cell.w or 1
                    if col + cw - 1 >= c0 and col <= c1 then
                        lineOut[#lineOut + 1] = cell.ch
                    end
                    col = col + cw
                end
            end
        end
        local piece = table.concat(lineOut):gsub("[ \t]+$", "")
        out[#out + 1] = piece
        if r < er then
            -- 同一邏輯列的自動折行不插入換行，還原成連續文字
            if not (seg and seg.softNext) then out[#out + 1] = "\n" end
        end
    end
    return table.concat(out)
end

local function scrollbarCanScroll(s)
    if not s then return false end
    local total = s._totalRows or 0
    return total > rowCount()
end

local function scrollbarMetrics(s, minH)
    if not s then return nil end
    local total = s._totalRows or 0
    -- 列數即時由視窗高度換算，延後重繪期間拖曳調整大小時捲軸仍同步縮放
    local rows = rowCount()
    if total <= rows or rows <= 0 then return nil end
    local bodyH = win.h - BODY_TOP
    local trackTop = SB_TRACK_TOP
    local trackH = math.max(1, bodyH - SB_TRACK_TOP * 2)
    local thumbH = trackH * rows / total
    local minThumb = minH or SB_MIN_EXPANDED
    if thumbH < minThumb then thumbH = minThumb end
    if thumbH > trackH then thumbH = trackH end
    local maxTop = math.max(1, total - rows + 1)
    local frac
    if s.autoFollow then
        frac = 1
    else
        local top = s.viewTop or maxTop
        frac = (maxTop <= 1) and 1 or math.clamp((top - 1) / (maxTop - 1), 0, 1)
    end
    local thumbY = trackTop + frac * (trackH - thumbH)
    return thumbY, thumbH, trackTop, trackH, maxTop
end

-- 佈局同步（僅在視窗尺寸變動時更新實例幾何）
local function syncScrollbarLayout()
    local w, h = win.w, win.h
    if w == sbLayoutW and h == sbLayoutH then return end
    sbLayoutW, sbLayoutH = w, h
    local bodyH = math.max(0, h - BODY_TOP)
    sbRoot.Position = UDim2.fromOffset(w - 17, 0)
    sbRoot.Size = UDim2.fromOffset(SB_SIZE, math.max(1, bodyH))
    local mainH = math.max(0, bodyH - 10)
    sbTrackMain.Size = UDim2.fromOffset(SB_SIZE, mainH)
    for r = 1, 10 do
        sbTrackParts[r + 1].Position = UDim2.fromOffset(0, bodyH - 10 + (r - 1))
    end
    if sbNoiseMain then
        sbNoiseMain.Size = UDim2.fromOffset(SB_SIZE, mainH)
        for r = 1, 10 do
            local lbl = sbNoiseLabels[r + 1]
            local y = bodyH - 10 + (r - 1)
            lbl.Parent.Position = UDim2.fromOffset(0, y)
            lbl.Position = UDim2.fromOffset(0, -y)
            lbl.Size = UDim2.fromOffset(SB_SIZE, bodyH)
        end
    end
    sbBottomBgParts[1].Position = UDim2.fromOffset(0, bodyH - 16)
    for j = 1, 8 do
        sbBottomBgParts[j + 1].Position = UDim2.fromOffset(0, bodyH - 8 + (j - 1))
    end
    sbArrowDown.Position = UDim2.fromOffset(SB_SIZE / 2, bodyH - SB_SIZE / 2)
end

-- WinUI ScrollBar 動畫：展開曲線 cubic-bezier(0, 0, 0, 1) 的解析解
local function sbBezierOut(t)
    local u = t ^ (1 / 3)
    return 3 * (1 - u) * u * u + u * u * u
end

local function sbExpandedNow()
    return sbHover or sbDragging ~= nil or sbArrow ~= nil
end

local function sbUpdateExpandTarget()
    local target = sbExpandedNow() and 1 or 0
    if sbExpandTarget ~= target then
        sbExpandTarget = target
        sbExpandFrom = sbExpandCur
        sbTrackFrom = sbTrackCur
        sbExpandTo = target
        sbTrackTo = target
        sbAnimStart = os.clock()
        sbAnimActive = true
    end
end

local function sbEvalAnim(now)
    if not sbAnimActive then return end
    local dt = math.max(0, now - sbAnimStart)
    local te = math.clamp(dt / SB_EXPAND_TIME, 0, 1)
    sbExpandCur = sbExpandFrom + (sbExpandTo - sbExpandFrom) * sbBezierOut(te)
    local tt = math.clamp(dt / SB_FADE_TIME, 0, 1)
    local inv = 1 - tt
    local k = 1 - inv * inv * inv
    sbTrackCur = sbTrackFrom + (sbTrackTo - sbTrackFrom) * k
    if te >= 1 and tt >= 1 then
        sbExpandCur = sbExpandTo
        sbTrackCur = sbTrackTo
        sbAnimActive = false
    end
end

local function updateScrollbarVisual(s)
    s = s or activeSession()
    syncScrollbarLayout()
    sbUpdateExpandTarget()
    sbEvalAnim(os.clock())

    local restY, restH = nil, nil
    if s then restY, restH = scrollbarMetrics(s, SB_MIN_RESTING) end
    if not restY then
        if sbRoot.Visible then sbRoot.Visible = false end
        if scrollThumb.Visible then scrollThumb.Visible = false end
        return
    end
    local expY, expH = scrollbarMetrics(s, SB_MIN_EXPANDED)
    local e = sbExpandCur
    local thumbY = restY + (expY - restY) * e
    local thumbH = restH + (expH - restH) * e

    if not sbRoot.Visible then sbRoot.Visible = true end
    -- 拇指：寬 2→10px、半徑 1→3、中心 x=10→8（根座標 x=9→3）
    local width = 2 + 8 * e
    local tx = 9 - 6 * e
    if not scrollThumb.Visible then scrollThumb.Visible = true end
    local tpos = UDim2.fromOffset(tx, thumbY)
    local tsize = UDim2.fromOffset(width, thumbH)
    if scrollThumb.Position ~= tpos then scrollThumb.Position = tpos end
    if scrollThumb.Size ~= tsize then scrollThumb.Size = tsize end
    local expandedLook = sbExpandTarget == 1
    local tcolor = expandedLook and SB_THUMB_EXPANDED_COLOR or SB_THUMB_REST_COLOR
    local ttrans = expandedLook and 0 or (1 - SB_THUMB_ALPHA)
    if scrollThumb.BackgroundColor3 ~= tcolor then scrollThumb.BackgroundColor3 = tcolor end
    if scrollThumb.BackgroundTransparency ~= ttrans then scrollThumb.BackgroundTransparency = ttrans end
    if scrollCorner then
        local want = UDim.new(0, 1 + 2 * e)
        if scrollCorner.CornerRadius ~= want then scrollCorner.CornerRadius = want end
    end

    local ta = sbTrackCur
    local showTrack = ta > 0.001
    if sbTrackVisible ~= showTrack then
        sbTrackVisible = showTrack
        for i = 1, #sbTrackParts do sbTrackParts[i].Visible = showTrack end
        for i = 1, #sbNoiseLabels do sbNoiseLabels[i].Visible = showTrack end
        sbTopBg.Visible = showTrack
        for i = 1, #sbBottomBgParts do sbBottomBgParts[i].Visible = showTrack end
        sbArrowUp.Visible = showTrack
        sbArrowDown.Visible = showTrack
    end
    if showTrack then
        local fillTrans = 1 - ta
        for i = 1, #sbTrackParts do
            local p = sbTrackParts[i]
            if math.abs(p.BackgroundTransparency - fillTrans) > 0.0005 then p.BackgroundTransparency = fillTrans end
        end
        for i = 1, #sbNoiseLabels do
            local p = sbNoiseLabels[i]
            if math.abs(p.ImageTransparency - fillTrans) > 0.0005 then p.ImageTransparency = fillTrans end
        end
        local upPressed = sbArrow ~= nil and sbArrow.btn == "up"
        local downPressed = sbArrow ~= nil and sbArrow.btn == "down"
        local upHover = sbBtnHover == "up"
        local downHover = sbBtnHover == "down"
        local upBgAlpha = upPressed and SB_BTN_PRESS_ALPHA or (upHover and SB_BTN_HOVER_ALPHA or 0)
        local upBgTrans = 1 - upBgAlpha * ta
        if math.abs(sbTopBg.BackgroundTransparency - upBgTrans) > 0.0005 then sbTopBg.BackgroundTransparency = upBgTrans end
        local downBgAlpha = downPressed and SB_BTN_PRESS_ALPHA or (downHover and SB_BTN_HOVER_ALPHA or 0)
        local downBgTrans = 1 - downBgAlpha * ta
        for i = 1, #sbBottomBgParts do
            local p = sbBottomBgParts[i]
            if math.abs(p.BackgroundTransparency - downBgTrans) > 0.0005 then p.BackgroundTransparency = downBgTrans end
        end
        local upArrowTrans = 1 - ((upPressed or upHover) and SB_ARROW_HOVER_ALPHA or SB_ARROW_ALPHA) * ta
        local downArrowTrans = 1 - ((downPressed or downHover) and SB_ARROW_HOVER_ALPHA or SB_ARROW_ALPHA) * ta
        if sbAssets.caretUp ~= "" and math.abs(sbArrowUp.ImageTransparency - upArrowTrans) > 0.0005 then sbArrowUp.ImageTransparency = upArrowTrans end
        if sbAssets.caretDown ~= "" and math.abs(sbArrowDown.ImageTransparency - downArrowTrans) > 0.0005 then sbArrowDown.ImageTransparency = downArrowTrans end
        local upScaleWant = upPressed and 0.875 or 1
        if sbArrowUpScale.Scale ~= upScaleWant then sbArrowUpScale.Scale = upScaleWant end
        local downScaleWant = downPressed and 0.875 or 1
        if sbArrowDownScale.Scale ~= downScaleWant then sbArrowDownScale.Scale = downScaleWant end
    end
end

win.refreshScrollbarOnly = updateScrollbarVisual

local function pointInScrollbar(m)
    local x0 = win.x + win.w - 17
    local x1 = win.x + win.w - 1
    local y0 = win.y + BODY_TOP
    local y1 = win.y + win.h - 1
    return m.X >= x0 and m.X < x1 and m.Y >= y0 and m.Y < y1
end

local function bodyPointHit(m)
    return m.X >= win.x + 1 and m.X <= win.x + win.w - 1
        and m.Y >= win.y + BODY_TOP and m.Y <= win.y + win.h - 1
end

local function selectionEdgeBlocked(m)
    if m.X <= win.x + 4 or m.X >= win.x + win.w - 4 then return true end
    if m.Y >= win.y + win.h - 4 then return true end
    return false
end

local function cellFromMouse(s, m)
    local rows = s._rows or rowCount()
    local cols = s._cols or colCount()
    local firstRow = s._firstRow or 1
    local total = s._totalRows or 0
    if total <= 0 then return nil end
    local lx = m.X - win.x
    local ly = m.Y - win.y - BODY_TOP
    local d = math.floor((ly - PAD_T) / ROW_H)
    if d < 0 then d = 0 elseif d > rows - 1 then d = rows - 1 end
    local col = math.floor((lx - PAD_L) / CELL_W)
    if col < 0 then col = 0 elseif col > cols - 1 then col = cols - 1 end
    local vr = firstRow + d
    if vr > total then vr = total end
    if vr < 1 then vr = 1 end
    return vr, col
end

local function setViewTopFromScrollbar(s, top, maxTop)
    if maxTop <= 1 then return end
    top = math.clamp(round(top), 1, maxTop)
    local follow = top >= maxTop
    if s.viewTop == top and s.autoFollow == follow and not s.followBlank then
        updateScrollbarVisual(s)
        return
    end
    s.viewTop = top
    s.autoFollow = follow
    s.followTop = maxTop
    s.followBlank = false
    invalidateRender()
    updateScrollbarVisual(s)
end

local function beginScrollbarDrag(s, m)
    local thumbY, thumbH, trackTop, trackH, maxTop = scrollbarMetrics(s, SB_MIN_EXPANDED)
    if not thumbY then return false end
    local localY = m.Y - (win.y + BODY_TOP)
    sbDragging = { s = s, offset = 0 }
    if localY >= thumbY and localY <= thumbY + thumbH then
        sbDragging.offset = localY - thumbY
    else
        sbDragging.offset = thumbH / 2
        local avail = math.max(1, trackH - thumbH)
        local frac = math.clamp((localY - trackTop - thumbH / 2) / avail, 0, 1)
        local newTop = 1 + round(frac * (maxTop - 1))
        setViewTopFromScrollbar(s, newTop, maxTop)
    end
    updateScrollbarVisual(s)
    return true
end

local function updateScrollbarDrag(m)
    local drag = sbDragging
    if not drag then return end
    local s = drag.s
    if activeSession() ~= s then
        sbDragging = nil
        return
    end
    local thumbY, thumbH, trackTop, trackH, maxTop = scrollbarMetrics(s, SB_MIN_EXPANDED)
    if not thumbY then return end
    local localY = m.Y - (win.y + BODY_TOP)
    local avail = math.max(1, trackH - thumbH)
    local frac = math.clamp((localY - drag.offset - trackTop) / avail, 0, 1)
    local newTop = 1 + round(frac * (maxTop - 1))
    setViewTopFromScrollbar(s, newTop, maxTop)
end

-- 箭頭步進：每次上／下移動 1 列
local function sbArrowStep(dir)
    local s = activeSession()
    if not s or not scrollbarCanScroll(s) then return false end
    local _, _, _, _, maxTop = scrollbarMetrics(s, SB_MIN_EXPANDED)
    if not maxTop then return false end
    local top
    if s.autoFollow then
        top = maxTop
    else
        top = math.clamp(s.viewTop or maxTop, 1, maxTop)
    end
    local newTop = math.clamp(top + dir, 1, maxTop)
    setViewTopFromScrollbar(s, newTop, maxTop)
    return true
end

local function updateSelectionDrag(m)
    local drag = selDragging
    if not drag then return end
    local s = drag.s
    if activeSession() ~= s or not s.selection then
        selDragging = nil
        return
    end
    if not drag.moved then
        local dx = m.X - drag.pressX
        local dy = m.Y - drag.pressY
        if dx * dx + dy * dy < 9 then return end
        drag.moved = true
    end
    local vr, col = cellFromMouse(s, m)
    if vr and (vr ~= s.selection.focusRow or col ~= s.selection.focusCol) then
        s.selection.focusRow = vr
        s.selection.focusCol = col
        refreshSelectionOverlay(s)
    end
end

local function handleTerminalRightClick(s)
    if not s then return end
    if s.selection then
        local text = win.termCopySelection(s)
        if text ~= nil then
            if text ~= "" and win.clipboardSet then win.clipboardSet(text) end
            win.termClearSelection(s)
        end
    elseif win.pasteClipboard then
        win.pasteClipboard(s)
    end
end

-- 每幀驅動：箭頭按住連發（50ms）＋展開／收起動畫（由既有 RenderStepped 連線呼叫）
local function stepScrollbar()
    if not alive then return end
    local now = os.clock()
    local changed = false
    if sbArrow then
        if now >= sbArrow.nextStep then
            if now - sbArrow.nextStep > 0.25 then
                -- 卡頓後不補發大量步進
                sbArrow.nextStep = now + SB_REPEAT_INTERVAL
            else
                local guard = 0
                while sbArrow and guard < 4 and now >= sbArrow.nextStep do
                    guard = guard + 1
                    sbArrow.nextStep = sbArrow.nextStep + SB_REPEAT_INTERVAL
                    if not sbArrowStep(sbArrow.dir) then
                        sbArrow = nil
                    end
                end
            end
            changed = true
        end
    end
    sbUpdateExpandTarget()
    if sbAnimActive then
        sbEvalAnim(now)
        changed = true
    end
    if changed then updateScrollbarVisual(activeSession()) end
end

local function sbHoverStateFromMouse(m)
    local s = activeSession()
    local canHover = s ~= nil and scrollbarCanScroll(s) and not dragState and not menuOpen and not win.settingsOpen
    local inZone = canHover and pointInScrollbar(m) and bodyPointHit(m)
    local btnHover = nil
    if inZone then
        local localY = m.Y - (win.y + BODY_TOP)
        local bodyH = win.h - BODY_TOP
        if localY < SB_SIZE then
            btnHover = "up"
        elseif localY >= bodyH - SB_SIZE then
            btnHover = "down"
        end
    end
    return inZone or false, btnHover
end

-- 滑鼠事件處理：抽取成具名函式，由 UIS 連接傳入設計座標
local function onTermMouseChanged(m)
    if sbDragging then
        updateScrollbarDrag(m)
    elseif selDragging then
        updateSelectionDrag(m)
    end
    if not sbDragging and not selDragging then
        local hov, btnHover = sbHoverStateFromMouse(m)
        if sbArrow then
            btnHover = sbBtnHover
        end
        if hov ~= sbHover or btnHover ~= sbBtnHover then
            sbHover = hov
            sbBtnHover = btnHover
            updateScrollbarVisual(activeSession())
        end
    end
end

local function onTermMousePressed(button, m)
    if button == "left" then
        if dragState or menuOpen or win.settingsOpen then return end
        if win.clickBlockedAt and (os.clock() - win.clickBlockedAt) < 0.08 then return end
        if not bodyPointHit(m) then return end
        local s = activeSession()
        if not s or not s._vrows then return end
        if scrollbarCanScroll(s) and pointInScrollbar(m) then
            local localY = m.Y - (win.y + BODY_TOP)
            local bodyH = win.h - BODY_TOP
            if localY < SB_SIZE then
                sbArrow = { btn = "up", dir = -1, nextStep = os.clock() + SB_REPEAT_INTERVAL }
                sbBtnHover = "up"
                sbArrowStep(-1)
                updateScrollbarVisual(s)
            elseif localY >= bodyH - SB_SIZE then
                sbArrow = { btn = "down", dir = 1, nextStep = os.clock() + SB_REPEAT_INTERVAL }
                sbBtnHover = "down"
                sbArrowStep(1)
                updateScrollbarVisual(s)
            else
                beginScrollbarDrag(s, m)
            end
            return
        end
        if selectionEdgeBlocked(m) then return end
        local vr, col = cellFromMouse(s, m)
        if not vr then return end
        s.selection = {
            anchorRow = vr,
            anchorCol = col,
            focusRow = vr,
            focusCol = col,
            cols = s._cols or colCount(),
            linesRef = s.lines,
            trimVersion = s._trimVersion or 0,
        }
        selDragging = { s = s, pressX = m.X, pressY = m.Y, moved = false }
        refreshSelectionOverlay(s)
    elseif button == "right" then
        if dragState or menuOpen or win.settingsOpen then return end
        if not bodyPointHit(m) then return end
        local s = activeSession()
        if not s then return end
        if scrollbarCanScroll(s) and pointInScrollbar(m) then return end
        handleTerminalRightClick(s)
    end
end

local function onTermMouseReleased(m)
    if sbDragging then
        sbDragging = nil
    end
    if sbArrow then
        sbArrow = nil
    end
    if selDragging then
        local drag = selDragging
        selDragging = nil
        local s = drag.s
        if s and s.selection and not drag.moved then
            s.selection = nil
            if activeSession() == s then refreshSelectionOverlay(s) end
        end
    end
    local hov, btnHover = sbHoverStateFromMouse(m)
    sbHover = hov
    sbBtnHover = btnHover
    updateScrollbarVisual(activeSession())
end

return {
    refreshSelectionOverlay = refreshSelectionOverlay,
    updateScrollbarVisual = updateScrollbarVisual,
    onTermMouseChanged = onTermMouseChanged,
    onTermMousePressed = onTermMousePressed,
    onTermMouseReleased = onTermMouseReleased,
    stepScrollbar = stepScrollbar,
}
end)()

function renderTerminal()
    renderDirty = false
    local s = activeSession()
    if not s then return end
    local cols = colCount()
    local rows = rowCount()
    local bg = s.bg or C.bg
    local fg = s.fg or C.fg
    if body.BackgroundColor3 ~= bg then body.BackgroundColor3 = bg end
    if terminalFocused and not ime.composing and textBox.Text ~= s.input then
        suppressSync = true
        textBox.Text = s.input
        textBox.CursorPosition = byteLenForCaret(s.input, s.caret) + 1
        suppressSync = false
        measureImeBase(s.input)
    end
    -- 已輸出的歷史列逐列快取折行結果：拖曳、打字、游標閃爍不需重算，
    -- 新增輸出時只折行新加入的列，欄數變動才全部重折
    local vrows = {}
    local wrapCache = s._wrapCache
    if wrapCache and wrapCache.linesRef == s.lines and wrapCache.cols == cols and wrapCache.version == s._lineVersion then
        local cached = wrapCache.vrows
        for i = 1, #cached do vrows[i] = cached[i] end
    else
        local oldMap = (wrapCache and wrapCache.linesRef == s.lines and wrapCache.cols == cols) and (wrapCache.lineSegs or {}) or nil
        local newMap = {}
        local wrapped = {}
        for _, line in ipairs(s.lines) do
            local segs = oldMap and oldMap[line]
            if not segs then
                segs = wrapText(line.text or "", cols)
            end
            newMap[line] = segs
            for j, seg in ipairs(segs) do
                seg.softNext = j < #segs
                wrapped[#wrapped + 1] = seg
            end
        end
        s._wrapCache = { linesRef = s.lines, cols = cols, version = s._lineVersion or 0, lineSegs = newMap, vrows = wrapped }
        for i = 1, #wrapped do vrows[i] = wrapped[i] end
    end
    local inputStartRow = #vrows + 1
    local caretSeg, caretCol = 1, 0
    local hasInputLine = true
    if s.pending and s.pending.anyKey then
        hasInputLine = false
    else
        local promptText
        if s.pending then
            promptText = s.pending.prompt or ""
        else
            promptText = promptFor(s)
        end
        local promptChars = utf8CharCount(promptText)
        local renderInput = s.input
        local markerPos = promptChars + s.caret
        if ime.composing then
            -- 組字期間游標後方若有既有文字，依原生 preedit 寬度預留格數把後方文字往右移，
            -- 避免原生組字字串與後方文字重疊
            local totalChars = utf8CharCount(s.input)
            local caret = math.clamp(ime.savedCaret, 0, totalChars)
            local bytePos = byteLenForCaret(s.input, caret)
            local suffix = s.input:sub(bytePos + 1)
            if suffix ~= "" then
                local padCells = math.max(1, math.ceil((ime.preeditW or 0) / CELL_W))
                renderInput = s.input:sub(1, bytePos) .. string.rep(" ", padCells) .. suffix
            end
            markerPos = promptChars + caret
        end
        local full = promptText .. renderInput
        local segs, cs, cc = wrapChars(full, cols, markerPos)
        for j, seg in ipairs(segs) do
            seg.softNext = j < #segs
            vrows[#vrows + 1] = seg
        end
        caretSeg, caretCol = cs or 1, cc or 0
    end
    local total = #vrows
    s._totalRows = total
    local maxTop = math.max(1, total - rows + 1)
    local colsChanged = s._lastCols ~= nil and s._lastCols ~= cols
    if s.autoFollow == nil then s.autoFollow = true end
    if s.viewTop == nil then s.viewTop = maxTop end
    if s.autoFollow then
        local top = s.viewTop
        if colsChanged then
            -- 寬度變化重新折行時維持底部對齊（與舊行為一致）
            top = maxTop
        else
            -- 高度變大：頂端可見列不動（下方留白，文字不跟著底部邊緣移動）
            -- 高度變小或新輸出超出：把頂端往上推到剛好能看見最後一列
            if top + rows - 1 < total then top = maxTop end
            if top > total then top = maxTop end
        end
        if top < 1 then top = 1 end
        s.viewTop = top
        s.followTop = top
        s.followBlank = top > maxTop
    else
        if colsChanged then
            s.autoFollow = true
            s.viewTop = maxTop
            s.followTop = maxTop
            s.followBlank = false
        else
            local follow = s.followTop or maxTop
            if s.followBlank then
                if maxTop > follow then
                    follow = maxTop
                    s.followBlank = false
                end
            else
                follow = maxTop
            end
            s.followTop = follow
            local upper = math.max(maxTop, follow)
            local top = s.viewTop
            if top < 1 then top = 1 elseif top > upper then top = upper end
            s.viewTop = top
        end
    end
    s._lastCols = cols
    local firstRow = s.viewTop
    s._firstRow = firstRow
    s._cols = cols
    s._rows = rows
    s._vrows = vrows
    poolCount = 0
    glyphCount = 0
    for d = 0, rows - 1 do
        local seg = vrows[firstRow + d]
        if seg then
            local col = 0
            local y = PAD_T + d * ROW_H
            local yText = y + GLYPH_DY
            local cells = seg.text ~= nil and cellsForSegment(seg) or seg
            for _, cell in ipairs(cells) do
                if not cell.marker then
                    local ch = cell.ch
                    if ch ~= " " and ch ~= "\t" and ch ~= "\r" then
                        local drawn = false
                        if useAtlas then
                            local code = cell.code or 0
                            local url, px, py, tileW
                            if code >= 33 and code <= 126 then
                                local idx = code - 32
                                url = atlasNarrow
                                px = (idx % N_COLS) * N_PX
                                py = math.floor(idx / N_COLS) * N_PY
                                tileW = N_TW
                            else
                                local nidx = ATLAS_NARROW[code]
                                if nidx then
                                    url = atlasNarrow
                                    px = (nidx % N_COLS) * N_PX
                                    py = math.floor(nidx / N_COLS) * N_PY
                                    tileW = N_TW
                                else
                                    local widx = ATLAS_WIDE[code]
                                    if widx then
                                        url = atlasWide
                                        px = (widx % W_COLS) * W_PX
                                        py = math.floor(widx / W_COLS) * W_PY
                                        tileW = W_TW
                                    end
                                end
                            end
                            if url then
                                local gl, st = acquireGlyph()
                                local gx = PAD_L + col * CELL_W
                                if st.x ~= gx or st.y ~= y then
                                    gl.Position = UDim2.fromOffset(gx, y)
                                    st.x, st.y = gx, y
                                end
                                if st.w ~= tileW then
                                    gl.Size = UDim2.fromOffset(tileW, ROW_H)
                                    st.w = tileW
                                end
                                if st.url ~= url then
                                    gl.Image = url
                                    st.url = url
                                    st.px = nil
                                end
                                if st.px ~= px or st.py ~= py or st.tw ~= tileW then
                                    gl.ImageRectOffset = Vector2.new(px, py)
                                    gl.ImageRectSize = Vector2.new(tileW, ROW_H)
                                    st.px, st.py, st.tw = px, py, tileW
                                end
                                if st.fg ~= fg then
                                    gl.ImageColor3 = fg
                                    st.fg = fg
                                end
                                drawn = true
                            end
                        end
                        if not drawn then
                            local lb, st = acquireLabel()
                            local lx = PAD_L + col * CELL_W
                            local lw = cell.w * CELL_W
                            if st.x ~= lx or st.y ~= yText then
                                lb.Position = UDim2.fromOffset(lx, yText)
                                st.x, st.y = lx, yText
                            end
                            if st.w ~= lw then
                                lb.Size = UDim2.fromOffset(lw, ROW_H + 4)
                                st.w = lw
                            end
                            if st.text ~= ch then
                                lb.Text = ch
                                st.text = ch
                            end
                            if st.fg ~= fg then
                                lb.TextColor3 = fg
                                st.fg = fg
                            end
                        end
                    end
                    col = col + cell.w
                end
            end
        end
    end
    for i = glyphCount + 1, #glyphPool do
        local st = glyphState[i]
        if st and st.visible then
            glyphPool[i].Visible = false
            st.visible = false
        end
    end
    for i = poolCount + 1, #pool do
        local st = labelState[i]
        if st and st.visible then
            pool[i].Visible = false
            st.visible = false
        end
    end
    local inputRow = inputStartRow + (caretSeg or 1) - 1
    local d = inputRow - firstRow
    if hasInputLine and d >= 0 and d < rows then
        cursorState.visible = true
        cursorState.x = PAD_L + caretCol * CELL_W
        cursorState.y = PAD_T + d * ROW_H
    else
        cursorState.visible = false
    end
    if ime.composing and cursorState.visible then
        textBox.Position = UDim2.fromOffset(cursorState.x, cursorState.y - 2)
        textBox.Size = UDim2.new(1, -(cursorState.x + PAD_R), 0, 26)
    end
    -- 供拖曳節流估算引擎搬移成本（字圖 ImageLabel + 後備 TextLabel）
    win.renderedTextEls = glyphCount + poolCount
    termUI.refreshSelectionOverlay(s)
    termUI.updateScrollbarVisual(s)
    applyCursorVisual()
end

track(RunService.RenderStepped:Connect(function()
    if not alive then return end
    if renderDirty then
        renderTerminal()
    end
    applyCursorVisual()
    termUI.stepScrollbar()
end))

-- 選取拖曳、右鍵複製／貼上、捲軸懸停與拖曳（以全域滑鼠座標命中，不增加攔截物件）
track(UserInputService.InputChanged:Connect(function(input)
    if not alive or win.closing or win.minimized then return end
    local ut = input.UserInputType
    if ut ~= Enum.UserInputType.MouseMovement and ut ~= Enum.UserInputType.Touch then return end
    termUI.onTermMouseChanged(mouseDesign())
end))

track(UserInputService.InputBegan:Connect(function(input)
    if not alive or win.closing or win.minimized then return end
    local ut = input.UserInputType
    if ut == Enum.UserInputType.MouseButton1 or ut == Enum.UserInputType.Touch then
        termUI.onTermMousePressed("left", mouseDesign())
    elseif ut == Enum.UserInputType.MouseButton2 then
        termUI.onTermMousePressed("right", mouseDesign())
    end
end))

track(UserInputService.InputEnded:Connect(function(input)
    if not alive then return end
    local ut = input.UserInputType
    if ut ~= Enum.UserInputType.MouseButton1 and ut ~= Enum.UserInputType.Touch then return end
    termUI.onTermMouseReleased(mouseDesign())
end))

end

--==========================================================================
-- 視口尺寸變更（Roblox 視窗縮放／全螢幕切換）
--==========================================================================
do
local rootScale = root:FindFirstChildOfClass("UIScale")
local function applyViewportChange()
    if not alive or win.closing then return end
    local cam = workspace.CurrentCamera
    local newVp = (cam and cam.ViewportSize) or vp
    if newVp.X <= 0 or newVp.Y <= 0 then return end
    if newVp.X == vp.X and newVp.Y == vp.Y then return end
    local oldDesignW, oldDesignH = designW, designH
    -- 變更前視窗是否正好置中（預設置中視窗在縮放後維持置中，手動搬移過的則只做邊界夾取）
    local wasCenteredX = math.abs(win.x - math.max(0, math.floor((oldDesignW - win.w) / 2))) <= 1
    local wasCenteredY = math.abs(win.y - math.max(0, math.floor((oldDesignH - win.h) / 2))) <= 1
    vp = newVp
    uiScale = math.min(1, vp.X / 1280, vp.Y / 720)
    if uiScale <= 0 then uiScale = 1 end
    designW = vp.X / uiScale
    designH = vp.Y / uiScale
    root.Size = UDim2.fromOffset(designW, designH)
    if rootScale then
        rootScale.Scale = uiScale
    end
    -- 中斷進行中的開關/還原/最大化動畫（關閉動畫已在上面排除）
    local animTarget = win.animTarget
    win.animTarget = nil
    if win.animating then
        win.animToken = (win.animToken or 0) + 1
        win.animating = false
        winScale.Scale = 1
        setWindowChromeFade(0)
        for _, sl in ipairs(shadowLayers) do
            sl.frame.BackgroundTransparency = 0.88
        end
        if win.minimized then
            outerFrame.Visible = false
            chipFrame.Visible = true
            chipFrame.Size = UDim2.fromOffset(224, 40)
        else
            outerFrame.Visible = true
        end
    end
    local function fitRestore(rr)
        if not rr then return end
        local w = math.min(rr.w, designW)
        local h = math.min(rr.h, designH)
        local dx = (designW - oldDesignW) / 2
        local dy = (designH - oldDesignH) / 2
        rr.w, rr.h = w, h
        rr.x = math.clamp(rr.x + dx, 0, math.max(0, designW - w))
        rr.y = math.clamp(rr.y + dy, 0, math.max(0, designH - h))
    end
    if win.state == "maximized" then
        fitRestore(win.restoreRect)
        applyWindowRect(fullRect())
    elseif win.state == "snapped-left" or win.state == "snapped-right" then
        fitRestore(win.restoreRect)
        applyWindowRect(halfRect(win.state == "snapped-left" and "left" or "right"))
    else
        local w, h, x, y
        if animTarget and not win.minimized then
            -- 還原/切換動畫中途視口變更：直接落到動畫目標矩形（而非停在半途的插值位置）
            w = math.min(animTarget.w, designW)
            h = math.min(animTarget.h, designH)
            if math.abs(animTarget.x - math.max(0, math.floor((oldDesignW - animTarget.w) / 2))) <= 1 then
                x = math.max(0, math.floor((designW - w) / 2))
            else
                x = math.clamp(animTarget.x + (designW - oldDesignW) / 2, 0, math.max(0, designW - w))
            end
            if math.abs(animTarget.y - math.max(0, math.floor((oldDesignH - animTarget.h) / 2))) <= 1 then
                y = math.max(0, math.floor((designH - h) / 2))
            else
                y = math.clamp(animTarget.y + (designH - oldDesignH) / 2, 0, math.max(0, designH - h))
            end
        else
            w = math.min(win.w, designW)
            h = math.min(win.h, designH)
            if wasCenteredX then
                x = math.max(0, math.floor((designW - w) / 2))
            else
                x = math.clamp(win.x, 0, math.max(0, designW - w))
            end
            if wasCenteredY then
                y = math.max(0, math.floor((designH - h) / 2))
            else
                y = math.clamp(win.y, 0, math.max(0, designH - h))
            end
        end
        applyWindowRect({ x = x, y = y, w = w, h = h })
    end
    if win.minimized then
        chipFrame.Position = UDim2.fromOffset(math.floor(designW / 2 - 112), designH - 52)
    end
    -- 分頁寬度隨視窗寬度調整
    if tabs[1] == nil or tabs[1].w ~= tabMetrics() then
        rebuildTabs()
    end
    layoutChrome()
    invalidateRender()
end
local camConn
local function bindViewportCamera()
    if camConn then
        pcall(function() camConn:Disconnect() end)
        camConn = nil
    end
    local cam = workspace.CurrentCamera
    if cam then
        camConn = cam:GetPropertyChangedSignal("ViewportSize"):Connect(function()
            if alive then applyViewportChange() end
        end)
        track(camConn)
    end
end
bindViewportCamera()
track(workspace:GetPropertyChangedSignal("CurrentCamera"):Connect(bindViewportCamera))
end

--==========================================================================
-- 清理
--==========================================================================
function cleanup()
    if not alive then return end
    alive = false
    win.animToken = (win.animToken or 0) + 1
    wantFocus = false
    terminalFocused = false
    dragState = nil
    for _, s in ipairs(sessions) do
        s._destroyed = true
        s.cancelFlag = true
    end
    for _, c in ipairs(conns) do
        pcall(function() c:Disconnect() end)
    end
    conns = {}
    pcall(function()
        if textBox:IsFocused() then
            textBox:ReleaseFocus(true)
        end
    end)
    pcall(function() ScreenGui:Destroy() end)
    -- 未開啟時這兩個面板不在 ScreenGui 底下，需另外銷毀
    pcall(function() if menuCanvas then menuCanvas:Destroy() end end)
    pcall(function() if settingsPanel then settingsPanel:Destroy() end end)
    if type(getgenv) == "function" and getgenv().__WIN11CMD_CLEANUP == cleanup then
        getgenv().__WIN11CMD_CLEANUP = nil
    end
end

--==========================================================================
-- 啟動
--==========================================================================
local first = newSession()
initSessionLines(first)
sessions[1] = first
activeIndex = 1
rebuildTabs()
layoutChrome()
applyStateVisuals("normal")
applyWindowRect(copyRect(win), true)
renderTerminal()
playOpenAnimation()
if type(getgenv) == "function" then
    getgenv().__WIN11CMD_CLEANUP = cleanup
end
task.delay(0.35, function()
    if alive then requestFocus() end
end)

return cleanup
