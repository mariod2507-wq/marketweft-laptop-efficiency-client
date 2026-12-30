# Marketweft Laptop Efficiency Client v0.1.0-candidate — Windows PowerShell 5.1+
# No administrator rights, permanent task, process termination, or power/driver changes.
[CmdletBinding()]
param(
    [ValidateSet('Trial','Monitor','Restore','Keep')][string]$Mode='Trial',
    [ValidateRange(1,30)][int]$Minutes=3,
    [ValidateRange(15,120)][int]$IntervalSeconds=30,
    [ValidateRange(60,95)][int]$Target=75
)
$ErrorActionPreference='Stop'
$Root=Join-Path $env:LOCALAPPDATA 'MarketweftEfficiencyClient'
$State=Join-Path $Root 'edge-trial-state.json'
$Policy='HKCU:\Software\Policies\Microsoft\Edge\Recommended'
$Names=@('SleepingTabsEnabled','SleepingTabsTimeout')
$Desired=@{SleepingTabsEnabled=1;SleepingTabsTimeout=300}
$script:Applied=$false
$script:Keep=$false
$script:BatteryAbsolute=@{}
$script:BatteryStaticSupported=$false
New-Item -ItemType Directory -Path $Root -Force | Out-Null
$mutex=[System.Threading.Mutex]::new($false,'Local\MarketweftEfficiencyClient')
$lock=$false

function Read-PolicyValue([string]$Path,[string]$Name) {
    if(-not (Test-Path -LiteralPath $Path)){return $null}
    $k=Get-Item -LiteralPath $Path
    if($k.GetValueNames() -contains $Name){
        return [pscustomobject]@{Value=$k.GetValue($Name);Kind=[string]$k.GetValueKind($Name)}
    }
    return $null
}
function Existing-Policy {
    foreach($p in @('HKCU:\Software\Policies\Microsoft\Edge','HKCU:\Software\Policies\Microsoft\Edge\Recommended','HKLM:\Software\Policies\Microsoft\Edge','HKLM:\Software\Policies\Microsoft\Edge\Recommended')){
        foreach($n in $Names){ if($null -ne (Read-PolicyValue $p $n)){return $true} }
    }
    return $false
}
function Restore-Edge {
    if(-not (Test-Path -LiteralPath $State)){Write-Host 'No Marketweft policy state to restore.';return}
    $saved=Get-Content -LiteralPath $State -Raw | ConvertFrom-Json
    if($saved.schema -ne 'marketweft.client.edge-trial.v1'){throw 'Unknown recovery file. No registry values changed.'}
    $conflicts=@()
    foreach($n in $Names){
        $v=Read-PolicyValue $Policy $n
        if($null -eq $v){continue}
        if($v.Kind -eq 'DWord' -and [int64]$v.Value -eq $Desired[$n]){
            Remove-ItemProperty -LiteralPath $Policy -Name $n -ErrorAction Stop
        } else {$conflicts+= $n}
    }
    if($conflicts.Count -eq 0){
        Remove-Item -LiteralPath $State -ErrorAction Stop
        Write-Host 'Marketweft-created recommended settings removed; previous state restored.'
    }else{
        Write-Warning ('Changed externally; left untouched: '+($conflicts -join ', ')+'. Recovery marker retained.')
    }
}
function Apply-Edge {
    if(Test-Path -LiteralPath $State){throw 'A previous trial is pending recovery. Run Restore Marketweft.cmd first.'}
    if(Existing-Policy){Write-Warning 'Existing Edge policy detected; not overwriting it. Change in Edge settings manually if appropriate.';return $false}
    # Record only the two previously absent values before creating either; recovery survives interruption.
    @{schema='marketweft.client.edge-trial.v1';createdUtc=[DateTime]::UtcNow.ToString('o');purpose='Recommended sleeping tabs only'} | ConvertTo-Json | Set-Content -LiteralPath $State -Encoding UTF8
    $script:Applied=$true
    foreach($p in @('HKCU:\Software\Policies\Microsoft','HKCU:\Software\Policies\Microsoft\Edge',$Policy)){
        if(-not (Test-Path -LiteralPath $p)){New-Item -Path $p -ErrorAction Stop | Out-Null}
    }
    foreach($n in $Names){
        if($null -ne (Read-PolicyValue $Policy $n)){throw 'A policy appeared during the trial; stop and review recovery.'}
        New-ItemProperty -LiteralPath $Policy -Name $n -PropertyType DWord -Value $Desired[$n] | Out-Null
    }
    Write-Host 'Recommended Edge setting: sleeping tabs enabled; inactivity timeout 5 minutes.'
    Write-Host 'Edge may ignore recommended policy on signed-in or managed profiles. No browser restart or tab closure.'
    return $true
}
function Median($Values){
    $a=@($Values | Where-Object {$null -ne $_} | Sort-Object)
    if($a.Count -eq 0){return $null}
    $i=[int][Math]::Floor($a.Count/2)
    if($a.Count%2){return [double]$a[$i]}
    return ([double]$a[$i-1]+[double]$a[$i])/2
}
function Round-Value($x,[int]$Digits=3){if($null -eq $x){return $null};return [Math]::Round([double]$x,$Digits)}
function Init-Battery {
    try{
        $data=@(Get-CimInstance -Namespace root/wmi -ClassName BatteryStaticData -OperationTimeoutSec 5)
        foreach($b in $data){
            if($null -ne $b.Capabilities -and $b.InstanceName){
                # BATTERY_CAPACITY_RELATIVE = 0x40000000; system battery = 0x80000000.
                $cap=[uint64]$b.Capabilities
                $script:BatteryAbsolute[[string]$b.InstanceName]=(($cap -band 1073741824) -eq 0 -and ($cap -band 2147483648) -ne 0)
            }
        }
        $script:BatteryStaticSupported=$true
    }catch{Write-Host 'Absolute battery units unavailable; watt readings will be omitted.'}
}
function Read-Battery {
    $online=$null;$critical=$false;$rate=$null;$pct=$null;$reason='Battery telemetry unavailable'
    try{
        $b=@(Get-CimInstance -Namespace root/wmi -ClassName BatteryStatus -OperationTimeoutSec 5 | Where-Object {$_.Active -ne $false})
        if($b.Count -gt 0){
            $online=(@($b | Where-Object {$_.PowerOnline -eq $true}).Count -gt 0)
            $critical=(@($b | Where-Object {$_.Critical -eq $true}).Count -gt 0)
            if($online){$reason='AC connected; wall watts not measured'}
            elseif($critical){$reason='Critical battery'}
            elseif($script:BatteryStaticSupported){
                $sum=0.0;$valid=$true
                foreach($x in $b){
                    $key=[string]$x.InstanceName
                    $r=$x.DischargeRate
                    if(-not $script:BatteryAbsolute.ContainsKey($key) -or -not $script:BatteryAbsolute[$key] -or $x.Discharging -ne $true -or $x.Charging -eq $true -or $null -eq $r -or [double]$r -le 0 -or [double]$r -gt 500000){$valid=$false;break}
                    $sum += [double]$r/1000
                }
                if($valid -and $sum -gt 0){$rate=$sum;$reason='Driver-reported absolute battery discharge W'}
                else{$reason='Battery rate missing, relative, invalid or not discharging'}
            }
        }
    }catch{}
    try{
        $levels=@(Get-CimInstance -ClassName Win32_Battery -Property EstimatedChargeRemaining,BatteryStatus -OperationTimeoutSec 5 | Where-Object {$null -ne $_.EstimatedChargeRemaining -and $_.EstimatedChargeRemaining -ge 0 -and $_.EstimatedChargeRemaining -le 100})
        if($levels.Count -gt 0){
            $pct=($levels | Measure-Object -Property EstimatedChargeRemaining -Minimum).Minimum
            if($null -eq $online -and @($levels | Where-Object {$_.BatteryStatus -eq 1}).Count -gt 0){$online=$false}
        }
    }catch{}
    return [pscustomobject]@{Online=$online;Critical=$critical;Percent=$pct;Watts=$rate;Reason=$reason}
}
function Sample([string]$Phase,[double]$Elapsed){
    $mem=Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Memory -Property AvailableMBytes,CommittedBytes,CommitLimit,PagesInputPersec,PagesOutputPersec -OperationTimeoutSec 5
    if($null -eq $mem.AvailableMBytes){throw 'Available memory counter unavailable; no estimate will be fabricated.'}
    $available=[Math]::Min($script:Usable,[double]$mem.AvailableMBytes/1024)
    $used=[Math]::Max(0,$script:Usable-$available)
    $cpu=$null;$edgePrivate=$null;$edgeCommit=$null;$edgeCount=$null
    try{$pr=Get-CimInstance -ClassName Win32_PerfFormattedData_PerfOS_Processor -Filter "Name='_Total'" -Property PercentProcessorTime -OperationTimeoutSec 5;if($null -ne $pr.PercentProcessorTime){$cpu=[double]$pr.PercentProcessorTime}}catch{}
    try{
        $edge=@(Get-CimInstance -ClassName Win32_PerfFormattedData_PerfProc_Process -Filter "Name='msedge' OR Name LIKE 'msedge#%'" -Property Name,WorkingSetPrivate,PrivateBytes -OperationTimeoutSec 5)
        $edgeCount=$edge.Count
        if($edgeCount -eq 0){$edgePrivate=0;$edgeCommit=0}
        else{
            if(@($edge | Where-Object {$null -eq $_.WorkingSetPrivate}).Count -eq 0){$edgePrivate=($edge | Measure-Object -Property WorkingSetPrivate -Sum).Sum/1GB}
            if(@($edge | Where-Object {$null -eq $_.PrivateBytes}).Count -eq 0){$edgeCommit=($edge | Measure-Object -Property PrivateBytes -Sum).Sum/1GB}
        }
    }catch{}
    $bat=Read-Battery
    if($bat.Critical -or ($bat.Online -ne $true -and $null -ne $bat.Percent -and $bat.Percent -le 15)){throw 'Battery low or critical. Plug in safely; the experiment has stopped.'}
    $commit=$null;$limit=$null
    if($null -ne $mem.CommittedBytes -and $null -ne $mem.CommitLimit -and $mem.CommitLimit -gt 0){
        $commit=[double]$mem.CommittedBytes/1GB;$limit=[double]$mem.CommitLimit/1GB
    }
    [pscustomobject]@{
        TimestampUtc=[DateTime]::UtcNow.ToString('o');Phase=$Phase;ElapsedSeconds=Round-Value $Elapsed 3
        UsableGiB=Round-Value $script:Usable;UsedGiB=Round-Value $used;AvailableGiB=Round-Value $available
        RamPercent=Round-Value (100*$used/$script:Usable) 2;CommittedGiB=Round-Value $commit;CommitLimitGiB=Round-Value $limit
        PagesInputPerSec=$mem.PagesInputPersec;PagesOutputPerSec=$mem.PagesOutputPersec
        CpuPercent=Round-Value $cpu 2;EdgePrivateWorkingSetGiB=Round-Value $edgePrivate;EdgePrivateCommitGiB=Round-Value $edgeCommit;EdgeProcessCount=$edgeCount
        BatteryOnline=$bat.Online;BatteryPercent=$bat.Percent;BatteryDischargeW=Round-Value $bat.Watts;BatteryReadingStatus=$bat.Reason
    }
}
function Collect-Phase([string]$Phase,[int]$Seconds,[string]$Csv){
    Write-Host ("=== "+$Phase+" : "+$Seconds+" seconds ===")
    $clock=[Diagnostics.Stopwatch]::StartNew()
    $rows=New-Object 'System.Collections.Generic.List[object]'
    $next=0
    while($true){
        $row=Sample $Phase $clock.Elapsed.TotalSeconds
        $rows.Add($row)
        $row | Export-Csv -LiteralPath $Csv -NoTypeInformation -Append -Encoding UTF8
        Write-Host ("{0,5:N0}s  RAM {1,6:N2} GiB ({2:N1}%)  CPU {3}%" -f $row.ElapsedSeconds,$row.UsedGiB,$row.RamPercent,$row.CpuPercent)
        if($clock.Elapsed.TotalSeconds -ge $Seconds -or $next -ge $Seconds){break}
        $next=[Math]::Min($Seconds,$next+$IntervalSeconds)
        # Avoid tight catch-up loops after suspension or unusually slow collection.
        if($clock.Elapsed.TotalSeconds -gt $next){$next=[Math]::Min($Seconds,[int]$clock.Elapsed.TotalSeconds+$IntervalSeconds)}
        $wait=$next-$clock.Elapsed.TotalSeconds
        if($wait -gt 0){Start-Sleep -Milliseconds ([int]($wait*1000))}
    }
    return ,($rows.ToArray())
}
function Summarise($Rows){
    $rows=@($Rows)
    if($rows.Count -lt 2){throw 'Insufficient measurements for a phase.'}
    $validPower=($rows.Count -ge 3);$joules=0.0;$elapsed=0.0
    for($i=0;$i -lt $rows.Count;$i++){
        $x=$rows[$i]
        if($x.BatteryOnline -ne $false -or $null -eq $x.BatteryDischargeW){$validPower=$false}
        if($i -gt 0){
            $previous=$rows[$i-1];$dt=[double]$x.ElapsedSeconds-[double]$previous.ElapsedSeconds
            if($dt -le 0 -or $dt -gt (1.8*$IntervalSeconds)){$validPower=$false}
            $elapsed += $dt
            if($null -ne $x.BatteryDischargeW -and $null -ne $previous.BatteryDischargeW){$joules+=($x.BatteryDischargeW+$previous.BatteryDischargeW)/2*$dt}
        }
    }
    $power=$null;$energy=$null
    if($validPower -and $elapsed -gt 0){$power=$joules/$elapsed;$energy=$joules}
    [pscustomobject]@{
        Samples=$rows.Count;WindowSeconds=Round-Value $elapsed 2;UsableGiB=$rows[0].UsableGiB
        MedianUsedGiB=Round-Value (Median ($rows | ForEach-Object {$_.UsedGiB}))
        PeakUsedGiB=Round-Value (($rows | Measure-Object -Property UsedGiB -Maximum).Maximum)
        MedianAvailableGiB=Round-Value (Median ($rows | ForEach-Object {$_.AvailableGiB}))
        MedianRamPercent=Round-Value (Median ($rows | ForEach-Object {$_.RamPercent})) 2
        MedianCommitGiB=Round-Value (Median ($rows | ForEach-Object {$_.CommittedGiB}))
        MedianCommitLimitGiB=Round-Value (Median ($rows | ForEach-Object {$_.CommitLimitGiB}))
        MedianCpuPercent=Round-Value (Median ($rows | ForEach-Object {$_.CpuPercent})) 2
        MedianEdgePrivateWorkingSetGiB=Round-Value (Median ($rows | ForEach-Object {$_.EdgePrivateWorkingSetGiB}))
        MedianPagesInputPerSec=Round-Value (Median ($rows | ForEach-Object {$_.PagesInputPerSec})) 2
        MedianPagesOutputPerSec=Round-Value (Median ($rows | ForEach-Object {$_.PagesOutputPerSec})) 2
        MeanBatteryDischargeW=Round-Value $power;IntegratedBatteryEnergyJ=Round-Value $energy 2
        PowerReading=if($validPower){'Driver telemetry; trapezoidal estimate'}else{'Not measured: AC or invalid/incomplete readings'}
    }
}
function Local-Target($Before){
    $required=[Math]::Max(0,[double]$Before.MedianUsedGiB-[double]$Before.UsableGiB*$Target/100)
    return [pscustomobject]@{Source='Local RAM threshold';RequiredGiB=Round-Value $required}
}
function Save-Report($Report,[string]$Dir){
    $Report | ConvertTo-Json -Depth 10 | Set-Content -LiteralPath (Join-Path $Dir 'summary.json') -Encoding UTF8
    $a=$Report.Before;$b=$Report.After
    $lines=@('MARKETWEFT LAPTOP EFFICIENCY TRIAL','',('Status: '+$Report.Status),('Action: '+$Report.Action),('Planning: '+$Report.BaselinePlan.Source),('RAM target: '+$Report.Target+'%'),'',
        ('Baseline median RAM (GiB): '+$a.MedianUsedGiB),('Baseline median CPU (%): '+$a.MedianCpuPercent),('Baseline paging input pages/s: '+$a.MedianPagesInputPerSec),('Required RAM reduction (GiB): '+$Report.BaselinePlan.RequiredGiB))
    if($null -ne $b){
        $lines+=@(('After median RAM (GiB): '+$b.MedianUsedGiB),('Observed RAM reduction (GiB): '+$Report.RamReductionGiB),
            ('After median CPU (%): '+$b.MedianCpuPercent),('After paging input pages/s: '+$b.MedianPagesInputPerSec),
            ('Before battery discharge W: '+$a.MeanBatteryDischargeW),('After battery discharge W: '+$b.MeanBatteryDischargeW),
            ('Observed battery power reduction (%): '+$Report.BatteryPowerReductionPercent),
            ('Before measured window seconds: '+$a.WindowSeconds),('After measured window seconds: '+$b.WindowSeconds))
    }
    $lines+=@('','Missing values mean not measured. Battery telemetry is not wall power. RAM/power observations do not establish equal completed work or causation. No CPU temperature sensor was read. No guaranteed savings. Recommended Edge policy can be ignored by user/profile settings. Check edge://policy and Edge performance settings.','Raw samples are in measurements.csv. Share summary.json or measurements.csv only if desired.')
    $lines | Set-Content -LiteralPath (Join-Path $Dir 'summary.txt') -Encoding UTF8
    Write-Host '';Write-Host ($lines -join [Environment]::NewLine);Write-Host "Results folder: $Dir"
}

try{
    try{$lock=$mutex.WaitOne(0)}catch [System.Threading.AbandonedMutexException]{$lock=$true}
    if(-not $lock){throw 'Another Marketweft session is active. Do not run experiments concurrently.'}
    if($Mode -eq 'Restore'){Restore-Edge;return}
    if(Test-Path -LiteralPath $State){throw 'Pending or retained settings detected. Run Restore Marketweft.cmd before a new trial.'}
    if($Mode -eq 'Keep'){
        Write-Host 'Only use this after reviewing a successful trial. This makes the recommended Edge setting persist until restored.'
        if((Read-Host 'Type KEEP to confirm') -cne 'KEEP'){return}
        if(Apply-Edge){$script:Keep=$true;Write-Host 'Settings retained. No background Marketweft service is running. Restore Marketweft.cmd removes only these values.'}
        return
    }
    Write-Host 'Save all active work before continuing. Keep the same workload, screen brightness and power source in both windows.'
    Write-Host 'Do not deliberately open extra heavy tabs or unplug a low battery. Ctrl+C stops the trial; Restore Marketweft.cmd is emergency recovery.'
    if($Mode -eq 'Trial' -and (Read-Host 'Type START to allow a temporary recommended Edge sleeping-tabs setting') -cne 'START'){return}
    if($Mode -eq 'Monitor' -and (Read-Host 'Type START to begin read-only observation') -cne 'START'){return}
    $os=Get-CimInstance -ClassName Win32_OperatingSystem -Property TotalVisibleMemorySize -OperationTimeoutSec 5
    $script:Usable=[double]$os.TotalVisibleMemorySize/1MB
    if($script:Usable -lt .25 -or $script:Usable -gt 4096){throw 'Usable RAM outside supported range.'}
    Init-Battery
    $dir=Join-Path $Root ([DateTime]::UtcNow.ToString('yyyyMMdd-HHmmss')+'-'+[Guid]::NewGuid().ToString('N').Substring(0,6))
    New-Item -ItemType Directory -Path $dir | Out-Null
    $csv=Join-Path $dir 'measurements.csv'
    Write-Host "Raw measurements: $csv"
    $before=Summarise (Collect-Phase 'Baseline' ($Minutes*60) $csv)
    $plan=Local-Target $before
    Write-Host ("{0}: target relief {1} GiB" -f $plan.Source,$plan.RequiredGiB)
    $report=[ordered]@{Schema='marketweft.client.laptop-trial.v1';Status='Baseline complete';Target=$Target;Action='None';Before=$before;After=$null;BaselinePlan=$plan;RamReductionGiB=$null;BatteryPowerReductionPercent=$null}
    if($Mode -eq 'Monitor'){
        $report.Status='Read-only measurement completed'
        Save-Report $report $dir
        return
    }
    if($plan.RequiredGiB -le 0.10){$report.Action='No change: median RAM near or below experimental target'}
    elseif(-not (Get-Process -Name msedge -ErrorAction SilentlyContinue)){$report.Action='No change: Edge not running'}
    elseif(Apply-Edge){
        $report.Action='Temporary recommended Edge sleeping tabs 5 minutes; policy effectiveness unverified'
        Write-Host 'Waiting 6 minutes for idle tabs to become eligible (no forced tab termination). Continue the same workflow.'
        for($minute=0;$minute -lt 6;$minute++){
            Start-Sleep -Seconds 60
            $check=Read-Battery
            if($check.Critical -or ($check.Online -ne $true -and $null -ne $check.Percent -and $check.Percent -le 15)){throw 'Battery low or critical during settling; plug in safely.'}
        }
    }else{$report.Action='No automatic change: an existing policy was detected'}
    if(-not $script:Applied){
        $report.Status='No intervention; baseline only'
        Save-Report $report $dir
        return
    }
    $report.Status='Intervention window pending'
    Save-Report $report $dir
    $after=Summarise (Collect-Phase 'After' ($Minutes*60) $csv)
    $report.After=$after
    $report.RamReductionGiB=Round-Value ($before.MedianUsedGiB-$after.MedianUsedGiB)
    if($null -ne $before.MeanBatteryDischargeW -and $null -ne $after.MeanBatteryDischargeW -and $before.MeanBatteryDischargeW -gt 0){
        $report.BatteryPowerReductionPercent=Round-Value (100*(1-$after.MeanBatteryDischargeW/$before.MeanBatteryDischargeW)) 2
    }
    try{Restore-Edge;if(-not (Test-Path -LiteralPath $State)){$script:Applied=$false;$report.Status='Trial observations complete; recommended settings restored'}else{$report.Status='Trial observations complete; restoration conflict, see console'}}catch{$report.Status='Trial observations complete; restoration incomplete, run Restore Marketweft.cmd'}
    Save-Report $report $dir
} catch {
    Write-Warning ("Trial stopped: "+$_.Exception.Message)
    if($script:Applied -and -not $script:Keep){Write-Warning 'Attempting policy restoration.'}
    exit 1
} finally{
    if($script:Applied -and -not $script:Keep){
        try{Restore-Edge}catch{Write-Warning 'Automatic restoration unsuccessful. Run Restore Marketweft.cmd and consult the README.'}
    }
    if($lock){$mutex.ReleaseMutex()}
    $mutex.Dispose()
}
