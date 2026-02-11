# Portable HTTP Server for Web UART Console
# Auto-finds available port, auto-stops after all files served
param([int]$Port = 0)

$root = $PSScriptRoot

# ── Files to serve (easy to extend) ──
$fileList = @(
    '/uart.html',
    '/lib/xterm.min.css',
    '/lib/xterm.min.js',
    '/lib/addon-fit.min.js',
    '/lib/addon-web-links.min.js'
)

$mime = @{
    '.html'='text/html; charset=utf-8'; '.css'='text/css; charset=utf-8'
    '.js'='application/javascript; charset=utf-8'
}

# ── Auto-find available port ──
if ($Port -eq 0) {
    $tmp = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
    $tmp.Start()
    $Port = ([System.Net.IPEndpoint]$tmp.LocalEndpoint).Port
    $tmp.Stop()
}

$tcp = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, $Port)
$tcp.Start()

$url = "http://localhost:$Port/uart.html"
$totalFiles = $fileList.Count
$served = @{}

Write-Host ""
Write-Host "  Web UART Console" -ForegroundColor Cyan
Write-Host "  URL: $url" -ForegroundColor White
Write-Host "  $totalFiles files, auto-stop when done`n" -ForegroundColor DarkGray

# Auto-open browser
Start-Process $url

function Send-Response($stream, $code, $status, $contentType, $body) {
    $hdr = "HTTP/1.1 $code $status`r`nContent-Type: $contentType`r`nContent-Length: $($body.Length)`r`nConnection: close`r`nCache-Control: no-cache`r`n`r`n"
    $hdrBytes = [System.Text.Encoding]::ASCII.GetBytes($hdr)
    $stream.Write($hdrBytes, 0, $hdrBytes.Length)
    if ($body.Length -gt 0) { $stream.Write($body, 0, $body.Length) }
}

try {
    while ($true) {
        $client = $tcp.AcceptTcpClient()
        $stream = $client.GetStream()
        $stream.ReadTimeout = 3000
        try {
            $buf = New-Object byte[] 4096
            $n = $stream.Read($buf, 0, $buf.Length)
            $req = [System.Text.Encoding]::ASCII.GetString($buf, 0, $n)
            $parts = (($req -split "`r`n")[0]) -split ' '
            $path = if ($parts.Length -ge 2) { $parts[1] } else { '/' }
            if ($path -eq '/') { $path = '/uart.html' }

            $filePath = Join-Path $root ($path.TrimStart('/') -replace '/', '\')
            $filePath = [System.IO.Path]::GetFullPath($filePath)

            if ($filePath.StartsWith($root) -and (Test-Path $filePath -PathType Leaf)) {
                $ext = [System.IO.Path]::GetExtension($filePath).ToLower()
                $ct = if ($mime.ContainsKey($ext)) { $mime[$ext] } else { 'application/octet-stream' }
                $body = [System.IO.File]::ReadAllBytes($filePath)
                Send-Response $stream 200 'OK' $ct $body

                if ($fileList -contains $path) {
                    $served[$path] = $true
                    $ts = Get-Date -Format 'HH:mm:ss'
                    Write-Host "  [$ts] 200 $path ($($served.Count)/$totalFiles)" -ForegroundColor Green
                }
            } else {
                $body = [System.Text.Encoding]::UTF8.GetBytes('404')
                Send-Response $stream 404 'Not Found' 'text/plain' $body
            }
        } catch {} finally {
            $stream.Close()
            $client.Close()
        }

        if ($served.Count -ge $totalFiles) {
            Write-Host "`n  All files served. Closing in 1s..." -ForegroundColor Cyan
            Start-Sleep -Seconds 1
            break
        }
    }
} finally {
    $tcp.Stop()
}
