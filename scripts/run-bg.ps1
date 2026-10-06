param(
  [Parameter(Mandatory)][string]$Script,
  [Parameter(Mandatory)][string]$Out,
  [string]$Err = "$Out.err",
  [string]$ScriptArgs = ''
)
$argList = @('-NoProfile','-ExecutionPolicy','Bypass','-File',$Script)
if ($ScriptArgs -ne '') { $argList += $ScriptArgs.Split(' ') }
Start-Process pwsh -ArgumentList $argList `
  -WindowStyle Hidden -RedirectStandardOutput $Out -RedirectStandardError $Err
Write-Output "BG STARTED: $Script $ScriptArgs -> $Out"
