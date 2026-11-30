#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$InstallPath,
    [string]$InstallerPath
)

$ErrorActionPreference = 'Stop'

function Select-SpotifyFolder {
    if ([Threading.Thread]::CurrentThread.GetApartmentState() -ne 'STA') {
        throw 'Run Install-Spotify.cmd to open the folder picker, or supply -InstallPath.'
    }

    Add-Type -AssemblyName System.Windows.Forms
    $dialog = New-Object System.Windows.Forms.FolderBrowserDialog
    try {
        $dialog.Description = 'Choose or create a dedicated, empty folder for Spotify on a local NTFS drive.'
        $dialog.ShowNewFolderButton = $true
        if ($dialog.ShowDialog() -eq [System.Windows.Forms.DialogResult]::OK) {
            return $dialog.SelectedPath
        }
    } finally {
        $dialog.Dispose()
    }
}

function Get-DirectoryEntry([string]$Path) {
    try {
        Get-Item -LiteralPath $Path -Force
    } catch [System.Management.Automation.ItemNotFoundException] {
        return
    }
}

function Test-SpotifyJunction($Entry, [string]$Destination) {
    if ($Entry.LinkType -ne 'Junction') { return $false }
    $target = [string](@($Entry.Target)[0])
    return ($target.TrimEnd('\') -eq $Destination)
}

function Test-SpotifySignature([string]$Path) {
    $signature = Get-AuthenticodeSignature -LiteralPath $Path
    return ($signature.Status -eq 'Valid' -and
        $signature.SignerCertificate.GetNameInfo('SimpleName', $false) -eq 'Spotify AB')
}

function Set-SpotifyShortcutIcon([string]$DefaultPath, [string]$Executable) {
    $programs = [Environment]::GetFolderPath('Programs')
    if (-not $programs) { return }

    $path = Join-Path $programs 'Spotify.lnk'
    $entry = Get-DirectoryEntry $path
    if (-not $entry -or $entry.Attributes -band [IO.FileAttributes]::ReparsePoint) { return }

    $shell = New-Object -ComObject WScript.Shell
    $shortcut = $shell.CreateShortcut($path)
    $defaultExe = Join-Path $DefaultPath 'Spotify.exe'
    $iconLocation = "$Executable,0"
    if ($shortcut.TargetPath -notin @($defaultExe, $Executable) -or $shortcut.IconLocation -eq $iconLocation) { return }

    $shortcut.IconLocation = $iconLocation
    $shortcut.Save()
    # Tell Explorer to refresh this shortcut without clearing other icon caches.
    if (-not ('DiySpotify.ShellNotifications' -as [type])) {
        Add-Type -Namespace DiySpotify -Name ShellNotifications -MemberDefinition @'
[System.Runtime.InteropServices.DllImport("shell32.dll", CharSet=System.Runtime.InteropServices.CharSet.Unicode)]
public static extern void SHChangeNotify(uint eventId, uint flags, string item, System.IntPtr extra);
'@
    }
    [DiySpotify.ShellNotifications]::SHChangeNotify(0x2000, 0x1005, $path, [IntPtr]::Zero)
}

function New-SpotifyJunction([string]$DefaultPath, [string]$Destination, $Existing) {
    $backupPath = $null
    $emptyDirectoryAcl = $null
    try {
        if ($Existing) {
            $backupName = 'Spotify.backup-' + [Guid]::NewGuid().ToString('N')
            try {
                Rename-Item -LiteralPath $DefaultPath -NewName $backupName
                $backupPath = Join-Path (Split-Path -Parent $DefaultPath) $backupName
                Write-Host "Previous Spotify directory preserved at $backupPath"
            } catch {
                $entry = Get-DirectoryEntry $DefaultPath
                if (-not $entry -or -not $entry.PSIsContainer -or $entry.Attributes -band [IO.FileAttributes]::ReparsePoint -or
                    (Get-ChildItem -LiteralPath $DefaultPath -Force | Select-Object -First 1)) {
                    throw
                }
                $acl = Get-Acl -LiteralPath $DefaultPath
                # A non-recursive delete fails if a file has appeared since the check.
                [IO.Directory]::Delete($DefaultPath)
                $emptyDirectoryAcl = $acl
            }
        }
        New-Item -ItemType Junction -Path $DefaultPath -Target $Destination | Out-Null
    } catch {
        if (-not (Get-DirectoryEntry $DefaultPath)) {
            if ($backupPath) {
                Rename-Item -LiteralPath $backupPath -NewName 'Spotify'
            } elseif ($emptyDirectoryAcl) {
                [IO.Directory]::CreateDirectory($DefaultPath) | Out-Null
                Set-Acl -LiteralPath $DefaultPath -AclObject $emptyDirectoryAcl
            }
        }
        throw
    }
}

if ($env:OS -ne 'Windows_NT') { throw 'This script requires Windows.' }
if (-not $PSBoundParameters.ContainsKey('InstallPath')) {
    $InstallPath = Select-SpotifyFolder
    if (-not $InstallPath) {
        Write-Host 'Installation canceled.'
        return
    }
}

$roamingPath = [Environment]::GetFolderPath('ApplicationData')
if (-not $roamingPath) { throw 'Windows did not report an AppData folder for the current user.' }
$defaultPath = Join-Path $roamingPath 'Spotify'

if ($InstallPath -notmatch '^[A-Za-z]:[\\/]') {
    throw 'Supply a full local path, such as D:\MyApps\Spotify.'
}
$targetPath = [IO.Path]::GetFullPath($InstallPath).TrimEnd('\')
if ($targetPath.Length -le 2 -or $targetPath.Substring(2).Contains(':') -or $targetPath -eq $defaultPath -or
    $targetPath.StartsWith("$defaultPath\", [StringComparison]::OrdinalIgnoreCase) -or
    $defaultPath.StartsWith("$targetPath\", [StringComparison]::OrdinalIgnoreCase)) {
    throw 'Choose a separate destination folder, outside the default Spotify directory.'
}

$drive = [IO.DriveInfo]::new([IO.Path]::GetPathRoot($targetPath))
if (-not $drive.IsReady -or $drive.DriveType -ne 'Fixed' -or $drive.DriveFormat -ne 'NTFS') {
    throw 'The destination must be on an available local NTFS drive.'
}

$pathToCheck = $targetPath
while ($pathToCheck) {
    $entry = Get-DirectoryEntry $pathToCheck
    if ($entry -and (-not $entry.PSIsContainer -or $entry.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
        throw "Choose a destination made up of regular directories: $pathToCheck"
    }
    $pathToCheck = Split-Path -Parent $pathToCheck
}

$spotifyExe = Join-Path $targetPath 'Spotify.exe'
$defaultExe = Join-Path $defaultPath 'Spotify.exe'
$downloadPath = $null
$mutex = [Threading.Mutex]::new($false, "Local\DIYSpotify-$([Security.Principal.WindowsIdentity]::GetCurrent().User.Value)")
$hasLock = $false

try {
    try { $hasLock = $mutex.WaitOne(0) } catch [Threading.AbandonedMutexException] { $hasLock = $true }
    if (-not $hasLock) { throw 'Another copy of this script is already running.' }

    $existing = Get-DirectoryEntry $defaultPath
    $hasJunction = Test-SpotifyJunction $existing $targetPath
    $alreadyInstalled = $hasJunction -and (Test-Path -LiteralPath $spotifyExe -PathType Leaf) -and
        (Test-SpotifySignature $spotifyExe)

    if (-not $alreadyInstalled) {
        if (Get-Process -Name Spotify, SpotifySetup, SpotifyInstaller, SpotifyFullSetup*, DIYSpotify-*-SpotifySetup -ErrorAction SilentlyContinue) {
            throw 'Close Spotify and any open Spotify installer, then try again.'
        }
        if (-not $hasJunction) {
            if ($existing -and (-not $existing.PSIsContainer -or $existing.Attributes -band [IO.FileAttributes]::ReparsePoint)) {
                throw "The default Spotify path already points elsewhere or is not a directory: $defaultPath"
            }
            if (Test-Path -LiteralPath $defaultExe -PathType Leaf) {
                throw 'Spotify is already installed in AppData. Uninstall it in Windows Settings first.'
            }
            if (Get-AppxPackage -Name SpotifyAB.SpotifyMusic) {
                throw 'The Microsoft Store version of Spotify is installed. Uninstall it in Windows Settings first.'
            }
            if ((Get-DirectoryEntry $targetPath) -and (Get-ChildItem -LiteralPath $targetPath -Force | Select-Object -First 1)) {
                throw "The destination already contains files: $targetPath"
            }
        }

        if ($InstallerPath) {
            $installer = (Get-Item -LiteralPath $InstallerPath).FullName
        } else {
            $downloadPath = Join-Path ([IO.Path]::GetTempPath()) ('DIYSpotify-' + [Guid]::NewGuid().ToString('N') + '-SpotifySetup.exe')
            Write-Host 'Downloading the official Spotify installer ...'
            Invoke-WebRequest -Uri 'https://download.scdn.co/SpotifySetup.exe' -UseBasicParsing -OutFile $downloadPath -TimeoutSec 120
            $installer = $downloadPath
        }
        if (-not (Test-SpotifySignature $installer)) {
            throw "The installer does not have a valid Spotify AB signature: $installer"
        }

        if (-not $hasJunction) {
            [IO.Directory]::CreateDirectory($targetPath) | Out-Null
            New-SpotifyJunction $defaultPath $targetPath $existing
        }

        Write-Host "Installing Spotify into $targetPath ..."
        $setupProcess = Start-Process -FilePath $installer -PassThru
        $deadline = (Get-Date).AddMinutes(4)
        do {
            Start-Sleep -Seconds 2
            $setupProcess.Refresh()
            if ($setupProcess.HasExited -and $setupProcess.ExitCode -ne 0) {
                throw "Spotify Setup exited with code $($setupProcess.ExitCode)."
            }
            if ($setupProcess.HasExited -and (Test-Path -LiteralPath $spotifyExe -PathType Leaf) -and (Test-SpotifySignature $spotifyExe)) {
                $alreadyInstalled = $true
                break
            }
        } while ((Get-Date) -lt $deadline)

        if (-not $alreadyInstalled) {
            throw 'Spotify Setup did not finish within four minutes. Check the installer window before retrying.'
        }
        if (-not (Test-SpotifyJunction (Get-DirectoryEntry $defaultPath) $targetPath)) {
            throw "Spotify Setup changed the directory junction at $defaultPath."
        }
    }

    try {
        Set-SpotifyShortcutIcon $defaultPath $spotifyExe
    } catch {
        Write-Warning "Spotify was installed, but its Start menu icon could not be refreshed: $($_.Exception.Message)"
    }
    Write-Host "Spotify is installed at $spotifyExe"
} finally {
    if ($hasLock) { $mutex.ReleaseMutex() }
    $mutex.Dispose()
    if ($downloadPath -and (Test-Path -LiteralPath $downloadPath -PathType Leaf)) {
        Remove-Item -LiteralPath $downloadPath -ErrorAction SilentlyContinue
    }
}
