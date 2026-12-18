<#
.SYNOPSIS
PowerShell runner for standalone skill repository api-graceful-shutdown-healthchecks.
#>
[CmdletBinding()]
param(
    [ValidateSet('Info', 'Checklist', 'Template', 'Validate', 'InstallLocal')]
    [string]$Mode = 'Info',
    [string]$Path = '',
    [string]$TargetDir = '.agents/skills/api-graceful-shutdown-healthchecks'
)

$ErrorActionPreference = 'Stop'
$SkillId = '049'
$SkillSlug = 'api-graceful-shutdown-healthchecks'
$RepoUrl = 'https://github.com/vbc-official/api-graceful-shutdown-healthchecks.git'

$RequiredInputs = @(
    @{ Field = 'Orchestrator'; Detail = 'Kubernetes (Pod lifecycle, preStop hook, terminationGracePeriodSeconds) or ECS/systemd.' },
    @{ Field = 'Runtime Stack'; Detail = 'Node.js (Fastify/Express), Python (Uvicorn/Gunicorn), or Go (http.Server.Shutdown).' },
    @{ Field = 'Dependencies'; Detail = 'PostgreSQL pool, Redis client, Kafka/queue consumers, and OTel batch exporters.' },
    @{ Field = 'Load Balancer'; Detail = 'ALB/Nginx/Envoy keep-alive idle timeout and deregistration delay.' }
)
$Checklist = @(
    'Distinct /healthz (liveness) and /readyz (readiness with draining state) endpoints.',
    'Ordered SIGTERM shutdown handler draining HTTP, workers, DB/Redis, and OTel.',
    'Aligned HTTP keepAliveTimeout exceeding upstream proxy idle timeout.',
    'Rolling-deploy load test confirming zero dropped requests / 502s.'
)

switch ($Mode) {
    'Info' {
        [PSCustomObject]@{
            Id = $SkillId
            Slug = $SkillSlug
            Title = 'Graceful Shutdown, Connection Draining, and Liveness/Readiness Probes'
            Category = 'Backend & API Architecture'
            RequiredInputs = $RequiredInputs.Count
            ChecklistItems = $Checklist.Count
            CloneCommand = "git clone $RepoUrl $TargetDir"
        } | Format-List
    }
    'Checklist' {
        for ($i = 0; $i -lt $Checklist.Count; $i++) {
            Write-Output ("{0}. [ ] {1}" -f ($i + 1), $Checklist[$i])
        }
    }
    'Template' {
        $outPath = if ($Path) { $Path } else { "$SkillSlug-input.json" }
        $tpl = [ordered]@{}
        foreach ($item in $RequiredInputs) { $tpl[$item.Field] = '' }
        $tpl | ConvertTo-Json -Depth 4 | Set-Content -Path $outPath -Encoding UTF8
        Write-Output "Created template at $outPath"
    }
    'Validate' {
        if (-not $Path -or -not (Test-Path $Path)) { throw "Provide an existing JSON file via -Path." }
        $payload = Get-Content -Path $Path -Raw -Encoding UTF8 | ConvertFrom-Json
        $missing = @()
        $present = @()
        foreach ($item in $RequiredInputs) {
            $f = $item.Field
            $val = $payload.$f
            if ($null -eq $val -or [string]::IsNullOrWhiteSpace([string]$val)) { $missing += $f } else { $present += $f }
        }
        [PSCustomObject]@{ Skill = $SkillSlug; Ready = ($missing.Count -eq 0); Present = $present; Missing = $missing } | ConvertTo-Json -Depth 4
        if ($missing.Count -gt 0) { exit 2 }
    }
    'InstallLocal' {
        git clone $RepoUrl $TargetDir
    }
}
