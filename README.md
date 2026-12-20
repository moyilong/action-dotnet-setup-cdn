# Install .NET SDK with optional CDN

这是一个可通过 `uses` 调用的 GitHub Composite Action，使用仓库内预置的 `install.sh` 安装一个或多个 .NET SDK，并可选地通过自定义 CDN/feed 下载 SDK 包。

## 文件结构

```text
install-dotnet-action/
├── action.yml
├── install.sh
└── README.md
```

## 用法：仓库内本地 Action

把 `install-dotnet-action/` 放到你的仓库中，然后在 workflow 里这样调用：

```yaml
steps:
  - uses: actions/checkout@v4

  - name: Install Dotnet
    uses: ./install-dotnet-action
    with:
      dotnet-sdk-version: 8.0, 9.0, 11.0.100
      dotnet-cdn: https://s3.moyilong.com/public-lfs/dotnet
      verbose: true
      timeout: 1200

  - name: Check dotnet
    run: dotnet --info
```

## 用法：独立仓库发布后调用

如果你把这个目录内容放到一个独立仓库的根目录，并打 tag，例如 `v1`，其他仓库可以这样使用：

```yaml
steps:
  - name: Install Dotnet
    uses: your-org/install-dotnet-action@v1
    with:
      dotnet-sdk-version: 11.0.100
      dotnet-cdn: https://s3.moyilong.com/public-lfs/dotnet
```

## Inputs

| 名称 | 必填 | 默认值 | 说明 |
| --- | --- | --- | --- |
| `dotnet-sdk-version` | 是 | 无 | 一个或多个版本，使用逗号、空格或换行分隔。完整版本（如 `11.0.100`）精确安装；`11.0` 或 `11` 自动安装该 channel 的最新 SDK。 |
| `dotnet-cdn` | 否 | 空 | 自定义 CDN/feed 地址。非空时会传给 `dotnet-install.sh --azure-feed`；输入 `11.0` 这类 channel 时，还会从 `<cdn>/Sdk/<channel>/latest.version` 解析具体版本，因此整个 SDK 下载过程都走 CDN；为空时使用官方源。 |
| `install-dir` | 否 | `$HOME/.dotnet` | SDK 安装目录。 |
| `timeout` | 否 | `600` | HTTP 单次请求超时秒数，必须为正整数。应用于安装脚本下载、CDN 版本查询和 SDK 下载，同时覆盖官方脚本固定的 15 秒连接超时。重试时每次重新计时，不是整个 Action 的总时限。 |
| `skip-non-versioned-files` | 否 | `true` | 为 `true` 时传入 `--skip-non-versioned-files`。 |
| `verbose` | 否 | `false` | 为 `true` 时传入 `dotnet-install.sh --verbose`，输出更详细的安装日志。 |

下载较慢时可设置 `timeout: 1200`（20 分钟）。直接运行 `install.sh` 时使用环境变量 `DOTNET_HTTP_TIMEOUT=1200`。

HTTP 下载需要 curl 7.71.0 或更新版本。安装脚本下载和 CDN 版本查询失败后会重试 3 次，间隔 2 秒，包含 TLS 握手失败（curl 错误 35）。SDK 下载沿用官方安装脚本的重试次数，同时启用对 TLS 等错误的重试。日志会打印安装脚本和版本查询的请求地址，便于定位失败阶段。

`dotnet-cdn` 控制 SDK 和版本查询的来源；安装脚本仍首先从 `https://dot.net/v1/dotnet-install.sh` 获取，重试失败后改从官方 `dotnet/install-scripts` GitHub 仓库获取。`timeout` 无法修复持续发生的 TLS 握手错误；如果重试后仍失败，需要检查 runner 到日志中目标地址的代理或网络连接。

## Outputs

| 名称 | 说明 |
| --- | --- |
| `dotnet-root` | 本次安装并写入 `DOTNET_ROOT` 的目录。 |

## 迁移前后的差异

你原来的写法：

```yaml
- name: Install Dotnet
  env:
    DOTNET_CDN: https://s3.moyilong.com/public-lfs/dotnet
    DOTNET_SDK_VERSION: 11.0.100
  run: |
    # ...安装脚本...
```

改成：

```yaml
- name: Install Dotnet
  uses: ./install-dotnet-action
  with:
    dotnet-sdk-version: 11.0.100
    dotnet-cdn: https://s3.moyilong.com/public-lfs/dotnet
```

后续步骤无需额外设置 `PATH` 或 `DOTNET_ROOT`，Action 会写入 `$GITHUB_PATH` 和 `$GITHUB_ENV`。

在 Linux runner 上，Action 会在检测不到 ICU 时通过可用的包管理器安装 ICU
运行库（Debian/Ubuntu 使用 `libicu-dev`，RPM 系使用 `libicu`，Alpine 使用
`icu-libs`）。如果 runner 没有包管理器或安装权限，请预先安装 ICU，或显式设置
`DOTNET_SYSTEM_GLOBALIZATION_INVARIANT=true` 以使用无全球化模式。
# action-dotnet-setup-cdn
