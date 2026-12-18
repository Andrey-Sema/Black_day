param([string]$A,[string]$B)
$ErrorActionPreference='Stop'
function Read-Run([string]$Stem){
    $result = Get-Content -LiteralPath ($Stem+'.json') -Raw | ConvertFrom-Json
    $battle = $result.segments | Where-Object segment -eq 'battle'
    $rows = @(Get-Content -LiteralPath ($Stem+'-handover.json') -Raw | ConvertFrom-Json)
    if($result.status -ne 'ok' -or $result.meta.handover_schema -ne 1 -or $battle.sim_path -ne 'cpp' -or $battle.sim_cpp_ticks -ne $battle.ticks -or $rows.Count -ne $result.handover_jobs){throw 'Invalid C++ report'}
    $next = $battle.start_tick
    foreach($row in $rows){
        $next += $row.ticks
        if($row.tick -ne $next -or $null -eq $row.state_native_ns -or $null -eq $row.events_native_ns){throw 'Missing native timing or tick gap'}
        $sum = $row.state_usec+$row.events_usec+$row.validate_usec+$row.project_usec+$row.publish_usec+$row.ack_usec
        if($sum -ne $row.total_usec){throw 'Outer spans do not reconcile'}
    }
    if($next -ne $battle.end_tick){throw 'Incomplete run'}
    [pscustomobject]@{Meta=$result.meta; Battle=$battle; Rows=$rows}
}
function Summary($run,[string]$label){
    $r=$run.Rows
    $metrics=[ordered]@{
        'present_total' = {$_.total_usec}
        'state_outer' = {$_.state_usec}
        'state_native' = {$_.state_native_ns.total / 1000.0}
        'state_outer_call' = {$_.state_call_usec}
        'state_gds_checks' = {$_.state_usec-$_.state_call_usec}
        'state_call_residual' = {$_.state_call_usec-$_.state_native_ns.total/1000.0}
        'state_actors_roster' = {$_.state_native_ns.actors_roster/1000.0}
        'state_squads_orders' = {$_.state_native_ns.squads_orders/1000.0}
        'state_structures' = {$_.state_native_ns.structures/1000.0}
        'state_effects' = {$_.state_native_ns.effects/1000.0}
        'events_outer' = {$_.events_usec}
        'events_native' = {$_.events_native_ns.total / 1000.0}
        'events_outer_call' = {$_.events_call_usec}
        'events_gds_decode' = {$_.events_usec-$_.events_call_usec}
        'validation' = {$_.validate_usec}
        'project_godot_world' = {$_.project_usec}
        'publish_display' = {$_.publish_usec}
        'ack' = {$_.ack_usec}
        'after_job_other' = {$_.after_job_usec}
        'worker_queue_delay' = {$_.queue_usec}
    }
    foreach($key in $metrics.Keys){
        $values = @($r | ForEach-Object -Process $metrics[$key] | Sort-Object)
        $mean=($values|Measure-Object -Average).Average
        [pscustomobject]@{Label=$label;Stage=$key;Mean_us=[Math]::Round($mean,2);P95_us=$values[[Math]::Ceiling(0.95*$values.Count)-1];Total_ms_per_second=[Math]::Round($mean*$values.Count/1000/$run.Battle.seconds,3)}
    }
}
$a1=Read-Run $A; $b1=Read-Run $B
foreach($k in @('scenario_sha256','save_sha256','journal_sha256','renderer','engine','gpu_api','window','vsync','max_fps','camera_home')){
    if((ConvertTo-Json -Compress -InputObject $a1.Meta.$k) -ne (ConvertTo-Json -Compress -InputObject $b1.Meta.$k)){throw "Different benchmark condition: $k"}
}
foreach($k in @('checksum','speed','start_tick','end_tick','ticks')){
    if($a1.Battle.$k -ne $b1.Battle.$k){throw "Different battle: $k"}
}
'A main';$a1.Battle|ConvertTo-Json -Compress
'B prototype';$b1.Battle|ConvertTo-Json -Compress
$rows=@(Summary $a1 'A')+@(Summary $b1 'B')
$rows|Format-Table -AutoSize
