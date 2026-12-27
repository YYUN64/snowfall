# kitty-snowfall

给 kitty 终端加一个圣诞雪花飘落的自定义 shader 背景。

- 白色六角雪花：六条主臂、成对侧枝、中心六边形
- 每片雪花独立旋转，下落时带轻微倾斜；只从窗口顶部进入，从底部离开
- 雪花只绘制在终端背景色上，文字、光标和其他前景内容不会被覆盖
- 依赖安装支持 `pacman`、`apt`、`dnf`
- `kitty` 和 `slangc` 作为依赖处理：已存在时安装不会重装、卸载不会删除；缺失时安装并记录，卸载时只删除本脚本安装的包

## 预览

![文字与雪花](preview-snowflakes-text.png)

![真实 cava 与雪花](preview-snowflakes-cava.png)

## 依赖

- kitty >= 0.49.0（自定义 shader 功能从 0.49.0 开始提供）
- Slang 编译器 `slangc`
- 普通 Unix 工具（bash、awk、coreutils）

安装脚本会在缺少 kitty 或 `slangc` 时自动调用系统包管理器：

| 包管理器 | kitty | slangc |
| --- | --- | --- |
| pacman | `kitty` | `shader-slang` |
| apt | `kitty` | `slang-compiler`（找不到时尝试 `shader-slang`） |
| dnf | `kitty` | `shader-slang`（官方源没有时使用 `--copr`） |

Ubuntu 的 `slang-compiler` 从 26.04 起提供。Fedora 上如果官方源没有
`shader-slang`，可以加 `--copr` 启用第三方仓库
[rustyclanker/slang](https://copr.fedorainfracloud.org/coprs/rustyclanker/slang/)；
脚本卸载时不会自动禁用该仓库。

## 安装

脚本和 shader 文件必须放在同一目录：

```text
kitty-snowfall.sh
snowfall.slang
snowfall.pipeline
```

以普通用户运行（不要用 sudo 运行脚本本身；需要安装软件包时脚本会调用 sudo）：

```bash
./kitty-snowfall.sh install
```

脚本会：

1. 检查 kitty 是否存在且版本 >= 0.49.0；不存在时安装
2. 检查 `slangc`；不存在时通过包管理器安装
3. 把 `snowfall.slang` 和 `snowfall.pipeline` 放到
   `~/.config/kitty/shaders/`
4. 在 `kitty.conf` 的 `custom_shaders` 中加入 `snowfall`，已有其他 shader
   时会追加而不是覆盖
5. 修改配置前在 `kitty.conf` 同目录生成
   `kitty.conf.bak-kitty-snowfall-*` 备份

kitty 如果正在运行且开启了 `auto_reload_config`，会自动重载配置；
没有自动重载时可手动执行 kitty 的 reload config 动作。

### 常用选项

```bash
./kitty-snowfall.sh install --no-pkg
./kitty-snowfall.sh install --pkg-manager pacman
./kitty-snowfall.sh install --copr
./kitty-snowfall.sh --help
```

- `--no-pkg`：不安装或卸载任何系统软件包，只处理 shader 和配置
- `--pkg-manager pacman|apt|dnf`：强制指定包管理器
- `--copr`：在 dnf/Fedora 上允许启用第三方 COPR 仓库
- `--config-dir DIR`：指定 kitty 配置目录（默认 `~/.config/kitty`）

## 卸载

```bash
./kitty-snowfall.sh uninstall
```

卸载会删除 `snowfall.slang`、`snowfall.pipeline` 以及 `kitty.conf` 中的
`snowfall` 配置项。依赖按安装时的记录处理：

- 原本就存在的 kitty / `slangc` 不会被卸载
- 脚本安装的 kitty / `slangc` 会被卸载
- 如果配置里还有其他 `custom_shaders`，会保留 `slangc`
- 用 `--no-pkg` 运行卸载则只移除 shader，不动任何系统包

## 自定义

- 帧率：修改 `snowfall.pipeline` 中的 `animation_step`（默认 33ms，约 30fps）
- 颜色、强度、背景匹配阈值：修改 `snowfall.slang` 顶部的
  `SNOW_COLOR`、`SNOW_INTENSITY`、`BG_TOLERANCE_START`、`BG_TOLERANCE_END`
- 雪花大小、密度、下落速度：修改 `snowfall.slang` 中三次
  `snow_layer(...)` 调用的参数
- 临时关闭：注释掉 `kitty.conf` 中的 `custom_shaders snowfall`

## 已知限制

- 雪花是在 kitty 最终画面上做后处理合成，只能按终端背景色判断空白区域；
  程序自己绘制了非终端背景色或背景图片的区域，雪花会被该内容遮住。
  这是由 kitty 自定义 shader 只提供末端合成插槽决定的。
- kitty 的自定义 shader 只提供整个 kitty 进程的全局时钟，没有“窗口刚打开”
的时间点，所以无法做到每次打开窗口都把雪花重置到顶部重新下落。当前实现
保证雪花只从窗口顶部进入、从底部离开，不会在屏幕中间突然出现或消失。
