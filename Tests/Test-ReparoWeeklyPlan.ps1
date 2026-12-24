# Side-effect-free. Compile the planner and pass exported XML, never a scheduler.
[CmdletBinding()]
param([string[]]$ExistingXml)
$ErrorActionPreference='Stop'
$repo=Split-Path $PSScriptRoot -Parent
if (-not ('ReparoWeekly' -as [type])) {
    Add-Type -Path "$repo\deploy\DesktopSetup\Weekly.cs" -ReferencedAssemblies System.Xml,Microsoft.CSharp,System.Core
}
$now=[datetime]'2026-12-18T11:00:00'
$job=Join-Path ([Environment]::GetFolderPath('CommonApplicationData')) 'Reparo\Reparo.ps1'
$powershell=Join-Path ([Environment]::SystemDirectory) 'WindowsPowerShell\v1.0\powershell.exe'
$xml=@"
<Task xmlns="http://schemas.microsoft.com/windows/2004/02/mit/task">
 <Triggers><CalendarTrigger><StartBoundary>2026-12-15T10:00:00-08:00</StartBoundary><ScheduleByWeek><WeeksInterval>1</WeeksInterval><DaysOfWeek><Tuesday /></DaysOfWeek></ScheduleByWeek></CalendarTrigger></Triggers>
 <Principals><Principal><UserId>S-1-5-18</UserId></Principal></Principals>
 <Settings><Enabled>false</Enabled></Settings>
 <Actions><Exec><Command>$powershell</Command><Arguments>-NoProfile -NonInteractive -ExecutionPolicy Bypass -File "$job" -New</Arguments></Exec></Actions>
</Task>
"@
$cases=@($xml)
foreach($file in $ExistingXml){$cases+=[IO.File]::ReadAllText($file)}
foreach ($sample in $cases) {
    $plan=[ReparoWeekly]::Plan($sample,$now)
    if(!$plan -or $plan -notlike '*2026-12-25T11:00:00</StartBoundary>*' -or $plan -notlike '*<Friday*') {throw 'Wrong next local Friday'}
    if([ReparoWeekly]::Plan($plan,$now) -cne $plan){throw 'Repeated setup rescheduled work'}
    if([ReparoWeekly]::Plan($sample,$now.AddMinutes(-1)) -notlike '*2026-12-18T11:00:00</StartBoundary>*'){throw 'Missed same-day slot'}
    $action=([xml]$plan).Task.Actions.Exec
    $call=[Text.Encoding]::Unicode.GetString([Convert]::FromBase64String(($action.Arguments -split ' ')[-1]))
    $app=Join-Path ([Environment]::GetFolderPath('ProgramFiles')) 'Reparo\Reparo.ps1'
    if ($action.Command -ine $powershell -or !$call.Contains("& '$app' -New } else { & '$job' -New") -or $call -match '\s-N\b|Force|Latest') {throw 'Weekly must call the installed engine with the stable switch'}
    foreach($field in 'Principals','Settings'){
        if(([xml]$plan).Task.$field.OuterXml -cne ([xml]$sample).Task.$field.OuterXml){throw "Changed $field"}
    }
}
foreach ($bad in @($xml.Replace(' -New',' -Force'),$xml.Replace('Tuesday','Monday'),$xml.Replace('S-1-5-18','S-1-5-19'),$xml.Replace('</Triggers>','<BootTrigger/></Triggers>'),$xml.Replace('</Actions>','<Exec/></Actions>'),$xml.Replace('Reparo.ps1','Custom.ps1'))) {
    if([ReparoWeekly]::Plan($bad,$now)){throw 'Unrelated task accepted'}
}
"PASS $($cases.Count) weekly plans, identity checks, Friday boundary, idempotence, settings and six negative cases. No task changed."
