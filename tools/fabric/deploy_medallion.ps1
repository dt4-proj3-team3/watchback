param(
    [string]$WorkspaceId = "ee9ff4be-4a01-40cd-b194-a92e69b0171a"
)

$ErrorActionPreference = "Stop"

$ApiBase = "https://api.fabric.microsoft.com/v1"

# ------------------------------------------------------------
# 1. 로컬 Notebook ↔ Fabric Item ID 매핑
# ------------------------------------------------------------

$Notebooks = @(
    # Silver
    @{
        Name = "00_silver_common"
        Path = "fabric/workspace/transformation/silver/00_silver_common(1).ipynb"
        ItemId = "cef271e7-3d55-4224-857f-3913e44b93b9"
    },
    @{
        Name = "01_validate_ghsa"
        Path = "fabric/workspace/transformation/silver/01_validate_ghsa(1).ipynb"
        ItemId = "7f26548f-5fdd-4841-8998-d3d37c983333"
    },
    @{
        Name = "02_normalize_ghsa"
        Path = "fabric/workspace/transformation/silver/02_normalize_ghsa(1).ipynb"
        ItemId = "9809b288-8d47-4bd9-aa0f-9c3b0ad66bde"
    },
    @{
        Name = "02a_build_ghsa_cvss"
        Path = "fabric/workspace/transformation/silver/02a_build_ghsa_cvss.ipynb"
        ItemId = $null
    },
    @{
        Name = "03_build_advisory_ghsa"
        Path = "fabric/workspace/transformation/silver/03_build_advisory_ghsa(1).ipynb"
        ItemId = "4dcff49e-47db-4900-8e0c-4a4b425c572d"
    },
    @{
        Name = "04_build_vuln_alias"
        Path = "fabric/workspace/transformation/silver/04_build_vuln_alias(1).ipynb"
        ItemId = "a25f3a87-6ab6-4fa3-a932-0a950a954485"
    },
    @{
        Name = "05_build_affected_range"
        Path = "fabric/workspace/transformation/silver/05_build_affected_range(1).ipynb"
        ItemId = "6f0e733c-6faf-491d-8aee-f9d72050879c"
    },
    @{
        Name = "07_build_active_cve_set"
        Path = "fabric/workspace/transformation/silver/07_build_active_cve_set(1).ipynb"
        ItemId = "da09426e-1939-48fc-b80c-ccf435b6ab1f"
    },
    @{
        Name = "08_validate_epss"
        Path = "fabric/workspace/transformation/silver/08_validate_epss(1).ipynb"
        ItemId = "e2ada858-15a9-4e21-a6f2-0dfd8a353829"
    },
    @{
        Name = "09_build_silver_epss"
        Path = "fabric/workspace/transformation/silver/09_build_silver_epss(1).ipynb"
        ItemId = "e1e0578a-1e34-4a9d-9136-939f86e252e8"
    },
    @{
        Name = "10_build_epss_distribution"
        Path = "fabric/workspace/transformation/silver/10_build_epss_distribution(1).ipynb"
        ItemId = "0e2f9df6-0e58-435f-ab3b-bbe5088a80f3"
    },
    @{
        Name = "11_validate_kev"
        Path = "fabric/workspace/transformation/silver/11_validate_kev_fabric_safe.ipynb"
        ItemId = "e300c8eb-3b7c-4e68-acb1-284b677dea8b"
    },
    @{
        Name = "12_build_silver_kev"
        Path = "fabric/workspace/transformation/silver/12_build_silver_kev_fabric_safe.ipynb"
        ItemId = "667e7957-34fc-4687-bd51-bab20e9de6ee"
    },
    @{
        Name = "13_reconcile_silver"
        Path = "fabric/workspace/transformation/silver/13_reconcile_silver_fabric_safe.ipynb"
        ItemId = "2359df02-6e7e-4323-ba0b-719ce9a20db7"
    },

    @{
        Name = "14_resolve_signal_snapshot_context"
        Path = "fabric/workspace/transformation/silver/14_resolve_signal_snapshot_context.ipynb"
        ItemId = $null
    },
    @{
        Name = "15_validate_ds_signal_view"
        Path = "fabric/workspace/transformation/silver/15_validate_ds_signal_view.ipynb"
        ItemId = $null
    }

    # ItemId가 없는 신규 Notebook은 배포 시 workspace를 이름으로 조회한다.
    # 정확히 하나의 기존 Item만 update하며, Item 생성은 이 스크립트 범위가 아니다.
)

$MissingPaths = @($Notebooks | Where-Object { -not (Test-Path -LiteralPath $_.Path) })
if ($MissingPaths.Count -gt 0) {
    $MissingList = ($MissingPaths | ForEach-Object { $_.Path }) -join ", "
    throw "Deployment notebook paths are missing: $MissingList"
}

# ------------------------------------------------------------
# 2. Fabric access token
# ------------------------------------------------------------

Write-Host ""
Write-Host "Getting Fabric access token..."

$Token = az account get-access-token `
    --resource https://api.fabric.microsoft.com `
    --query accessToken `
    --output tsv

if (-not $Token) {
    throw "Fabric access token을 가져오지 못했습니다. az login 상태를 확인하세요."
}

$Headers = @{
    Authorization = "Bearer $Token"
    "Content-Type" = "application/json"
}

function Resolve-NotebookItemId {
    param(
        [Parameter(Mandatory)]
        [hashtable]$Notebook
    )

    if ($Notebook.ItemId) {
        return $Notebook.ItemId
    }

    $ListUrl = "$ApiBase/workspaces/$WorkspaceId/notebooks"
    $Response = Invoke-RestMethod -Method Get -Uri $ListUrl -Headers $Headers
    $Matches = @($Response.value | Where-Object { $_.displayName -eq $Notebook.Name })

    if ($Matches.Count -ne 1) {
        throw "Notebook '$($Notebook.Name)' Item을 정확히 하나 찾지 못했습니다. count=$($Matches.Count). Create API로 먼저 생성하고 이름 중복을 확인하세요."
    }

    $Notebook.ItemId = $Matches[0].id
    return $Notebook.ItemId
}
# ------------------------------------------------------------
# 3. LRO 완료 대기
# ------------------------------------------------------------

function Wait-FabricOperation {
    param(
        [Parameter(Mandatory)]
        [string]$OperationId
    )

    while ($true) {

        Start-Sleep -Seconds 5

        $OperationUrl = "$ApiBase/operations/$OperationId"

        $Result = Invoke-RestMethod `
            -Method Get `
            -Uri $OperationUrl `
            -Headers @{ Authorization = "Bearer $Token" }

        if ($Result.status -eq "Succeeded") {
            return
        }

        if ($Result.status -eq "Failed") {
            throw "Fabric operation failed: $($Result | ConvertTo-Json -Depth 10)"
        }

        Write-Host "    status: $($Result.status)"
    }
}

# ------------------------------------------------------------
# 4. Notebook 배포
# ------------------------------------------------------------

$Success = @()
$Failed = @()

foreach ($Notebook in $Notebooks) {

    Write-Host ""
    Write-Host "================================================="
    Write-Host "Deploying: $($Notebook.Name)"
    Write-Host "================================================="

    try {

        $ResolvedItemId = Resolve-NotebookItemId -Notebook $Notebook
        Write-Host "ItemId: $ResolvedItemId"

        if (-not (Test-Path $Notebook.Path)) {
            throw "Local file not found: $($Notebook.Path)"
        }

        # ipynb → Base64
        $Bytes = [System.IO.File]::ReadAllBytes($Notebook.Path)
        $Base64 = [Convert]::ToBase64String($Bytes)

        $Payload = @{
            definition = @{
                format = "ipynb"
                parts = @(
                    @{
                        path = "notebook-content.ipynb"
                        payload = $Base64
                        payloadType = "InlineBase64"
                    }
                )
            }
        } | ConvertTo-Json -Depth 10

        $Url = "$ApiBase/workspaces/$WorkspaceId/notebooks/$ResolvedItemId/updateDefinition"

        $Response = Invoke-WebRequest `
            -Method Post `
            -Uri $Url `
            -Headers $Headers `
            -Body $Payload `
           
        if ($Response.StatusCode -eq 200) {

            Write-Host "SUCCESS: $($Notebook.Name) (200)"
            $Success += $Notebook.Name
            continue
        }

        if ($Response.StatusCode -ne 202) {
            throw "Unexpected HTTP status: $($Response.StatusCode) $($Response.Content)"
        }

        $OperationId = $Response.Headers["x-ms-operation-id"]

        if (-not $OperationId) {
            throw "202 응답에서 x-ms-operation-id를 찾지 못했습니다."
        }

        Write-Host "Operation: $OperationId"

        Wait-FabricOperation -OperationId $OperationId

        Write-Host "SUCCESS: $($Notebook.Name)"

        $Success += $Notebook.Name
    }
    catch {

        Write-Host "FAILED: $($Notebook.Name)"
        Write-Host $_

        $Failed += $Notebook.Name
    }
}

# ------------------------------------------------------------
# 5. 결과 요약
# ------------------------------------------------------------

Write-Host ""
Write-Host "================================================="
Write-Host "DEPLOYMENT SUMMARY"
Write-Host "================================================="

Write-Host ""
Write-Host "Succeeded: $($Success.Count)"

foreach ($Name in $Success) {
    Write-Host "  [OK] $Name"
}

Write-Host ""
Write-Host "Failed: $($Failed.Count)"

foreach ($Name in $Failed) {
    Write-Host "  [FAIL] $Name"
}

Write-Host ""

if ($Failed.Count -gt 0) {
    exit 1
}

exit 0
