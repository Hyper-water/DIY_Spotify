# DIY Spotify

在 Windows 上为 Spotify 官网桌面版选择安装文件夹。双击启动后，可以在窗口中浏览磁盘并新建或选择文件夹，例如 `D:\MyApps\Spotify` 或 `E:\Apps\Spotify`。

## 快速开始

1. [下载安装工具 ZIP](https://github.com/Hyper-water/DIY_Spotify/raw/refs/heads/main/downloads/DIY_Spotify.zip)。如果 ZIP 的右键**属性**里有**解除锁定**，勾选并应用，然后解压。
2. 在平时使用 Spotify 的 Windows 账户下，双击解压目录中的 **`Install-Spotify.cmd`**。
3. 在弹出的窗口中，选择一个本地 NTFS 磁盘上的空文件夹，或用**新建文件夹**按钮创建一个专用目录。选好后点击**确定**。点击**取消**会退出安装。
4. 等窗口显示 `Spotify is installed at …\Spotify.exe`，就可以从开始菜单打开 Spotify。

需要 Windows 10 或 Windows 11、Windows PowerShell 5.1、网络连接以及可写的本地 NTFS 目标盘。通常无须以管理员身份运行。如果装过官网版或 Microsoft Store 版，请先在 Windows **设置 → 应用**中卸载。

## 命令行用法

在解压目录打开 PowerShell。传入 `-InstallPath` 可以直接指定一个空目录或尚未创建的目录。省略该参数会打开文件夹选择窗口。

```powershell
powershell.exe -NoProfile -STA -ExecutionPolicy RemoteSigned -File .\Install-Spotify.ps1 -InstallPath 'E:\My Apps\Spotify'
```

已有 Spotify 官网安装器或相应架构的完整安装包时，可以传入 `-InstallerPath`。脚本会验证 Spotify AB 数字签名。

```powershell
powershell.exe -NoProfile -STA -ExecutionPolicy RemoteSigned -File .\Install-Spotify.ps1 -InstallerPath 'D:\Downloads\SpotifySetup.exe'
```

## 常见问题

### 为什么 Windows 的安装路径还显示在 C 盘？

脚本从 Spotify 下载官方安装器并验证 Spotify AB 数字签名。安装前，它会将 `%APPDATA%\Spotify` 建为 Windows 的 NTFS 目录联接，指向你选的文件夹。Spotify 可以继续使用默认路径，程序文件实际存储在目标盘。可以用 PowerShell 查看联接指向和程序文件。

```powershell
$link = Get-Item -LiteralPath "$env:APPDATA\Spotify"
$link | Select-Object LinkType, Target
Get-Item -LiteralPath (Join-Path (@($link.Target)[0]) 'Spotify.exe')
```

Spotify 的缓存和离线下载可能占用其他目录。若也要迁移它们，可以在 Spotify 的 **设置 → 存储**中更改离线存储位置。

### 开始菜单仍显示通用图标怎么办？

脚本会把已有 Spotify 开始菜单快捷方式的图标来源指向目标盘的 `Spotify.exe`。如果 Windows 仍显示缓存的图标，关闭并重开开始菜单。若通用图标仍在，右键取消固定，再搜索 Spotify 并选择**固定到开始屏幕**。

### 如果下载或安装中断怎么办？

关闭 Spotify 安装器窗口，然后用同一个目标目录重试。下载失败时也可以改用 `-InstallerPath`。如果脚本报告原 AppData 目录已备份，会打印 `Spotify.backup-…` 的完整路径，方便你找回旧文件。

### 如何卸载？

在 Windows **设置 → 应用 → 已安装的应用**中卸载 Spotify。卸载完成后，如需重装到 C 盘，先确认 `%APPDATA%\Spotify` 是否仍是这次创建的目录联接。如果仍存在且 `Target` 和你选的目录一致，可以在资源管理器中删除这个联接，再运行 Spotify 官网安装器。

这是独立的 PowerShell 工具。Spotify 安装器和应用由 Spotify AB 提供。
