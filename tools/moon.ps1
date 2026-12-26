# Prefer a project-local SDK when one is present, without changing user settings.
$localSdk = Join-Path $PSScriptRoot '..\.work\sdk'
$originalHome = $env:MOON_HOME
$originalPath = $env:Path
try {
    if (Test-Path -LiteralPath (Join-Path $localSdk 'bin\moon.exe')) {
        $env:MOON_HOME = (Resolve-Path -LiteralPath $localSdk).Path
        $env:Path = "$env:MOON_HOME\bin;$env:Path"
    }
    & moon @args
    $code = $LASTEXITCODE
} finally {
    $env:MOON_HOME = $originalHome
    $env:Path = $originalPath
}
exit $code
