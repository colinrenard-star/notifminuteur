# ============================================================
#  Rappel Minuteur - version Windows portable (aucune installation)
#  Te rappelle de lancer un minuteur a chaque reveil du PC.
# ============================================================
Add-Type -AssemblyName PresentationFramework, PresentationCore, WindowsBase, System.Windows.Forms, System.Drawing

# Une seule instance a la fois
$created = $false
$script:mutex = New-Object System.Threading.Mutex($true, 'Local\RappelMinuteurPortable', [ref]$created)
if (-not $created) { exit }

# ---------- Reglages (fichier a cote du script, donc portable sur la cle) ----------
# Dossier de l'appli (fonctionne en script .ps1 comme en .exe)
$script:baseDir = $PSScriptRoot
if (-not $script:baseDir) { $script:baseDir = Split-Path -Parent ([System.Diagnostics.Process]::GetCurrentProcess().MainModule.FileName) }
$script:cfgPath = Join-Path $script:baseDir 'reglages.json'
$script:cfg = @{ remindOnWake = $true }
if (Test-Path $script:cfgPath) {
    try {
        $j = Get-Content $script:cfgPath -Raw | ConvertFrom-Json
        if ($null -ne $j.remindOnWake) { $script:cfg.remindOnWake = [bool]$j.remindOnWake }
    } catch { }
}
function Save-Cfg { try { ($script:cfg | ConvertTo-Json) | Set-Content -Path $script:cfgPath -Encoding UTF8 } catch { } }

# ---------- Barre de titre sombre + coins arrondis (Windows 11, ignore sinon) ----------
Add-Type @"
using System;
using System.Runtime.InteropServices;
public static class DwmTweaks {
    [DllImport("dwmapi.dll")] public static extern int DwmSetWindowAttribute(IntPtr hwnd, int attr, ref int val, int size);
}
"@
function Set-WindowStyle($w) {
    try {
        $h = (New-Object System.Windows.Interop.WindowInteropHelper($w)).Handle
        $v = 1; [void][DwmTweaks]::DwmSetWindowAttribute($h, 20, [ref]$v, 4)
        $c = 2; [void][DwmTweaks]::DwmSetWindowAttribute($h, 33, [ref]$c, 4)
    } catch { }
}

# ---------- Styles "verre" partages ----------
$glassStyle = @'
<Style x:Key="GlassBtn" TargetType="Button">
  <Setter Property="Foreground" Value="White"/>
  <Setter Property="FontSize" Value="15"/>
  <Setter Property="Margin" Value="5"/>
  <Setter Property="Padding" Value="16,9"/>
  <Setter Property="Cursor" Value="Hand"/>
  <Setter Property="Template">
    <Setter.Value>
      <ControlTemplate TargetType="Button">
        <Border x:Name="bd" CornerRadius="14" Background="#2EFFFFFF" BorderBrush="#66FFFFFF" BorderThickness="1" Padding="{TemplateBinding Padding}">
          <ContentPresenter HorizontalAlignment="Center" VerticalAlignment="Center"/>
        </Border>
        <ControlTemplate.Triggers>
          <Trigger Property="IsMouseOver" Value="True"><Setter TargetName="bd" Property="Background" Value="#59FFFFFF"/></Trigger>
          <Trigger Property="IsPressed" Value="True"><Setter TargetName="bd" Property="Background" Value="#85FFFFFF"/></Trigger>
        </ControlTemplate.Triggers>
      </ControlTemplate>
    </Setter.Value>
  </Setter>
</Style>
<Style x:Key="Card" TargetType="Border">
  <Setter Property="CornerRadius" Value="28"/>
  <Setter Property="Background" Value="#26FFFFFF"/>
  <Setter Property="BorderBrush" Value="#55FFFFFF"/>
  <Setter Property="BorderThickness" Value="1"/>
  <Setter Property="Padding" Value="22"/>
  <Setter Property="Margin" Value="8"/>
</Style>
'@

# ---------- Fenetre principale ----------
$mainXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Title="Rappel Minuteur" Width="720" Height="470" MinWidth="360" MinHeight="420"
        WindowStartupLocation="CenterScreen" Foreground="White"
        FontFamily="Segoe UI Variable Text, Segoe UI">
  <Window.Background>
    <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
      <GradientStop Color="#FF2B2F77" Offset="0"/>
      <GradientStop Color="#FF1B6F8A" Offset="0.6"/>
      <GradientStop Color="#FF2FA89A" Offset="1"/>
    </LinearGradientBrush>
  </Window.Background>
  <Window.Resources>
    $glassStyle
  </Window.Resources>
  <ScrollViewer VerticalScrollBarVisibility="Auto">
    <Grid x:Name="Layout" Margin="16">
      <Grid.ColumnDefinitions>
        <ColumnDefinition Width="*"/>
        <ColumnDefinition Width="*"/>
      </Grid.ColumnDefinitions>
      <Grid.RowDefinitions>
        <RowDefinition Height="Auto"/>
        <RowDefinition Height="*"/>
      </Grid.RowDefinitions>

      <Border x:Name="RingCard" Style="{StaticResource Card}" Grid.Column="0" Grid.Row="0" Grid.RowSpan="2">
        <Grid Width="200" Height="200" HorizontalAlignment="Center" VerticalAlignment="Center">
          <Ellipse Width="180" Height="180" Stroke="#33FFFFFF" StrokeThickness="12"/>
          <Ellipse x:Name="Ring" Width="180" Height="180" Stroke="White" StrokeThickness="12"
                   StrokeDashCap="Round" StrokeDashArray="0,100" Visibility="Collapsed"
                   RenderTransformOrigin="0.5,0.5">
            <Ellipse.RenderTransform><RotateTransform Angle="-90"/></Ellipse.RenderTransform>
          </Ellipse>
          <StackPanel VerticalAlignment="Center" HorizontalAlignment="Center">
            <TextBlock x:Name="TimeText" Text="--:--" FontSize="44" FontWeight="SemiBold" HorizontalAlignment="Center"/>
            <TextBlock x:Name="StatusText" Text="aucun minuteur" Opacity="0.75" HorizontalAlignment="Center"/>
          </StackPanel>
        </Grid>
      </Border>

      <Border x:Name="CtrlCard" Style="{StaticResource Card}" Grid.Column="1" Grid.Row="0" Grid.RowSpan="2">
        <StackPanel>
          <TextBlock Text="Lancer un minuteur" FontSize="18" FontWeight="SemiBold" Margin="5,0,0,10"/>
          <WrapPanel x:Name="Presets"/>
          <StackPanel Orientation="Horizontal" Margin="5,10,0,0">
            <TextBox x:Name="Custom" Text="20" Width="64" FontSize="15" Padding="8" Foreground="White"
                     Background="#22FFFFFF" BorderBrush="#66FFFFFF" CaretBrush="White"/>
            <TextBlock Text="min" VerticalAlignment="Center" Margin="8,0,4,0"/>
            <Button x:Name="BtnCustom" Content="Lancer" Style="{StaticResource GlassBtn}"/>
          </StackPanel>
          <Button x:Name="BtnStop" Content="Arrêter" Style="{StaticResource GlassBtn}" Visibility="Collapsed" HorizontalAlignment="Left"/>
          <Separator Margin="0,14" Opacity="0.3"/>
          <CheckBox x:Name="ChkWake" Content="Me rappeler à chaque réveil du PC" Foreground="White" Margin="5,0,0,10"/>
          <Button x:Name="BtnTest" Content="Tester le rappel" Style="{StaticResource GlassBtn}" HorizontalAlignment="Left"/>
          <TextBlock Text="La fermeture de la fenêtre garde l'appli active dans la zone de notification (près de l'horloge)."
                     TextWrapping="Wrap" FontSize="12" Opacity="0.65" Margin="5,12,0,0"/>
        </StackPanel>
      </Border>
    </Grid>
  </ScrollViewer>
</Window>
"@

# ---------- Fenetre de notification (petit format, en bas a droite) ----------
$script:popupXaml = @"
<Window xmlns="http://schemas.microsoft.com/winfx/2006/xaml/presentation"
        xmlns:x="http://schemas.microsoft.com/winfx/2006/xaml"
        Width="400" SizeToContent="Height" WindowStyle="None" AllowsTransparency="True"
        Background="Transparent" Topmost="True" ShowInTaskbar="False" ShowActivated="False"
        ResizeMode="NoResize" Foreground="White" FontFamily="Segoe UI Variable Text, Segoe UI">
  <Window.Resources>
    $glassStyle
  </Window.Resources>
  <Border Margin="12" CornerRadius="24" BorderBrush="#77FFFFFF" BorderThickness="1" Padding="18">
    <Border.Background>
      <LinearGradientBrush StartPoint="0,0" EndPoint="1,1">
        <GradientStop Color="#F01E2A6B" Offset="0"/>
        <GradientStop Color="#F0137A86" Offset="1"/>
      </LinearGradientBrush>
    </Border.Background>
    <Border.Effect><DropShadowEffect BlurRadius="24" ShadowDepth="4" Opacity="0.5"/></Border.Effect>
    <StackPanel>
      <TextBlock x:Name="PTitle" FontSize="19" FontWeight="SemiBold"/>
      <TextBlock x:Name="PBody" Margin="0,4,0,12" Opacity="0.85" TextWrapping="Wrap"/>
      <WrapPanel x:Name="PButtons"/>
    </StackPanel>
  </Border>
</Window>
"@

$script:app = New-Object System.Windows.Application
$script:app.ShutdownMode = [System.Windows.ShutdownMode]::OnExplicitShutdown
$script:win = [System.Windows.Markup.XamlReader]::Parse($mainXaml)

$script:ringCard   = $script:win.FindName('RingCard')
$script:ctrlCard   = $script:win.FindName('CtrlCard')
$script:ring       = $script:win.FindName('Ring')
$script:timeText   = $script:win.FindName('TimeText')
$script:statusText = $script:win.FindName('StatusText')
$script:presets    = $script:win.FindName('Presets')
$script:customBox  = $script:win.FindName('Custom')
$script:btnCustom  = $script:win.FindName('BtnCustom')
$script:btnStop    = $script:win.FindName('BtnStop')
$script:chkWake    = $script:win.FindName('ChkWake')
$script:btnTest    = $script:win.FindName('BtnTest')

# ---------- Minuteur ----------
$script:end = $null
$script:total = 0
$script:lastReminder = [datetime]::MinValue
$script:quit = $false
$script:wakeItems = @(@('5 min',5), @('10 min',10), @('15 min',15), @('30 min',30), @('60 min',60), @('Plus tard',0))

function Format-Clock($sec) {
    $s = [int][Math]::Ceiling([Math]::Max(0, $sec))
    if ($s -ge 3600) {
        return ('{0}:{1:00}:{2:00}' -f [int][Math]::Floor($s / 3600), [int][Math]::Floor(($s % 3600) / 60), ($s % 60))
    }
    return ('{0:00}:{1:00}' -f [int][Math]::Floor($s / 60), ($s % 60))
}

function Update-UI {
    $running = ($null -ne $script:end)
    if ($running) {
        $rem = [Math]::Max(0, ($script:end - (Get-Date)).TotalSeconds)
        $txt = Format-Clock $rem
        $prog = if ($script:total -gt 0) { $rem / $script:total } else { 0 }
        $dc = New-Object System.Windows.Media.DoubleCollection
        [void]$dc.Add($prog * 43.98)
        [void]$dc.Add(100)
        $script:ring.StrokeDashArray = $dc
        $script:ring.Visibility = [System.Windows.Visibility]::Visible
        $script:statusText.Text = 'en cours'
        $script:btnStop.Visibility = [System.Windows.Visibility]::Visible
        $script:win.Title = "⏱ $txt · Rappel Minuteur"
        $script:tray.Text = "Minuteur : $txt"
    } else {
        $txt = '--:--'
        $script:ring.Visibility = [System.Windows.Visibility]::Collapsed
        $script:statusText.Text = 'aucun minuteur'
        $script:btnStop.Visibility = [System.Windows.Visibility]::Collapsed
        $script:win.Title = 'Rappel Minuteur'
        $script:tray.Text = 'Rappel Minuteur'
    }
    $script:timeText.Text = $txt
}

function Start-Timer([int]$min) {
    $script:total = $min * 60
    $script:end = (Get-Date).AddSeconds($script:total)
    Update-UI
    try { $script:tray.ShowBalloonTip(2000, 'Minuteur lancé', "$min min", [System.Windows.Forms.ToolTipIcon]::Info) } catch { }
}

function Stop-Timer {
    $script:end = $null
    Update-UI
}

function Show-Popup($title, $body, $items, $autoClose) {
    $p = [System.Windows.Markup.XamlReader]::Parse($script:popupXaml)
    $p.FindName('PTitle').Text = $title
    $p.FindName('PBody').Text = $body
    $panel = $p.FindName('PButtons')
    foreach ($it in $items) {
        $b = New-Object System.Windows.Controls.Button
        $b.Content = $it[0]
        $b.Tag = [int]$it[1]
        $b.Style = $p.FindResource('GlassBtn')
        $b.Add_Click({
            param($s, $e)
            $m = [int]$s.Tag
            $w = [System.Windows.Window]::GetWindow($s)
            if ($m -gt 0) { Start-Timer $m }
            $w.Close()
        })
        [void]$panel.Children.Add($b)
    }
    $p.Add_SizeChanged({
        param($s, $e)
        $wa = [System.Windows.SystemParameters]::WorkArea
        $s.Left = $wa.Right - $s.ActualWidth - 8
        $s.Top = $wa.Bottom - $s.ActualHeight - 8
    })
    if ($autoClose -gt 0) {
        $t = New-Object System.Windows.Threading.DispatcherTimer
        $t.Interval = [TimeSpan]::FromSeconds($autoClose)
        $t.Tag = $p
        $t.Add_Tick({
            param($s, $e)
            $s.Stop()
            try { $s.Tag.Close() } catch { }
        })
        $t.Start()
        $p.Tag = $t
    }
    $p.Show()
}

function Show-WakePrompt {
    [System.Media.SystemSounds]::Asterisk.Play()
    Show-Popup '⏱ Pense au minuteur !' 'Choisis une durée pour lancer un minuteur.' $script:wakeItems 60
}

function Invoke-Wake {
    if (-not $script:cfg.remindOnWake) { return }
    if ($null -ne $script:end) { return }
    if (((Get-Date) - $script:lastReminder).TotalSeconds -lt 20) { return }
    $script:lastReminder = Get-Date
    Show-WakePrompt
}

function Finish-Timer {
    $script:end = $null
    Update-UI
    [System.Media.SystemSounds]::Exclamation.Play()
    $mins = [int]($script:total / 60)
    Show-Popup '⏰ Minuteur terminé' "Tes $mins minutes sont écoulées." @(@('OK',0), @('+5 min',5), @('+10 min',10)) 0
}

function Show-Main {
    $script:win.Show()
    $script:win.WindowState = [System.Windows.WindowState]::Normal
    [void]$script:win.Activate()
}

# ---------- Format adaptatif : grande fenetre = 2 colonnes, petite = empile ----------
function Apply-Layout {
    if ($script:win.ActualWidth -ge 640) {
        [System.Windows.Controls.Grid]::SetColumn($script:ringCard, 0)
        [System.Windows.Controls.Grid]::SetRow($script:ringCard, 0)
        [System.Windows.Controls.Grid]::SetColumnSpan($script:ringCard, 1)
        [System.Windows.Controls.Grid]::SetRowSpan($script:ringCard, 2)
        [System.Windows.Controls.Grid]::SetColumn($script:ctrlCard, 1)
        [System.Windows.Controls.Grid]::SetRow($script:ctrlCard, 0)
        [System.Windows.Controls.Grid]::SetColumnSpan($script:ctrlCard, 1)
        [System.Windows.Controls.Grid]::SetRowSpan($script:ctrlCard, 2)
    } else {
        [System.Windows.Controls.Grid]::SetColumn($script:ringCard, 0)
        [System.Windows.Controls.Grid]::SetRow($script:ringCard, 0)
        [System.Windows.Controls.Grid]::SetColumnSpan($script:ringCard, 2)
        [System.Windows.Controls.Grid]::SetRowSpan($script:ringCard, 1)
        [System.Windows.Controls.Grid]::SetColumn($script:ctrlCard, 0)
        [System.Windows.Controls.Grid]::SetRow($script:ctrlCard, 1)
        [System.Windows.Controls.Grid]::SetColumnSpan($script:ctrlCard, 2)
        [System.Windows.Controls.Grid]::SetRowSpan($script:ctrlCard, 1)
    }
}
$script:win.Add_SizeChanged({ Apply-Layout })
$script:win.Add_SourceInitialized({ Set-WindowStyle $script:win })
$script:win.Add_Closing({
    param($s, $e)
    if (-not $script:quit) { $e.Cancel = $true; $s.Hide() }
})

# ---------- Boutons ----------
foreach ($m in 5, 10, 15, 30, 60) {
    $b = New-Object System.Windows.Controls.Button
    $b.Content = "$m min"
    $b.Tag = $m
    $b.Style = $script:win.FindResource('GlassBtn')
    $b.Add_Click({ param($s, $e) Start-Timer ([int]$s.Tag) })
    [void]$script:presets.Children.Add($b)
}
$script:btnCustom.Add_Click({
    $n = 0
    if ([int]::TryParse($script:customBox.Text, [ref]$n)) {
        if ($n -lt 1) { $n = 1 }
        if ($n -gt 600) { $n = 600 }
        $script:customBox.Text = "$n"
        Start-Timer $n
    }
})
$script:btnStop.Add_Click({ Stop-Timer })
$script:btnTest.Add_Click({ Show-WakePrompt })
$script:chkWake.IsChecked = $script:cfg.remindOnWake
$script:chkWake.Add_Click({
    $script:cfg.remindOnWake = [bool]$script:chkWake.IsChecked
    Save-Cfg
})

# ---------- Icone dans la zone de notification ----------
function New-TrayIcon {
    $bmp = [System.Drawing.Bitmap]::new(32, 32)
    $g = [System.Drawing.Graphics]::FromImage($bmp)
    $g.SmoothingMode = [System.Drawing.Drawing2D.SmoothingMode]::AntiAlias
    $g.FillEllipse([System.Drawing.SolidBrush]::new([System.Drawing.Color]::FromArgb(255, 27, 111, 138)), 1, 1, 30, 30)
    $pen = [System.Drawing.Pen]::new([System.Drawing.Color]::White, 3)
    $g.DrawEllipse($pen, 4, 4, 24, 24)
    $g.DrawLine($pen, 16, 16, 16, 9)
    $g.DrawLine($pen, 16, 16, 21, 19)
    $g.Dispose()
    return [System.Drawing.Icon]::FromHandle($bmp.GetHicon())
}
$script:tray = New-Object System.Windows.Forms.NotifyIcon
$script:tray.Icon = New-TrayIcon
$script:tray.Text = 'Rappel Minuteur'
$menu = New-Object System.Windows.Forms.ContextMenuStrip
[void]$menu.Items.Add('Ouvrir', $null, { Show-Main })
[void]$menu.Items.Add('Minuteur 5 min', $null, { Start-Timer 5 })
[void]$menu.Items.Add('Minuteur 15 min', $null, { Start-Timer 15 })
[void]$menu.Items.Add('Minuteur 30 min', $null, { Start-Timer 30 })
[void]$menu.Items.Add('Quitter', $null, {
    $script:quit = $true
    $script:tray.Visible = $false
    $script:tray.Dispose()
    $script:app.Shutdown()
})
$script:tray.ContextMenuStrip = $menu
$script:tray.Add_DoubleClick({ Show-Main })
$script:tray.Visible = $true

# ---------- Boucle : minuteur + detection du reveil de veille ----------
# Si plus de 20 s s'ecoulent entre deux battements de 0,5 s, le PC vient de se reveiller.
$script:lastTick = Get-Date
$script:ticker = New-Object System.Windows.Threading.DispatcherTimer
$script:ticker.Interval = [TimeSpan]::FromMilliseconds(500)
$script:ticker.Add_Tick({
    $now = Get-Date
    $gap = ($now - $script:lastTick).TotalSeconds
    $script:lastTick = $now
    if ($gap -gt 20) { Invoke-Wake }
    if (($null -ne $script:end) -and ($now -ge $script:end)) { Finish-Timer }
    Update-UI
})
$script:ticker.Start()

Apply-Layout
Update-UI
$script:win.Show()
[void]$script:app.Run()
