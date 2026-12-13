# Enumerate executable statement starts and condition outcomes from the original
# AST. Each probe in the disposable copy records the original line number.
using namespace System.Management.Automation.Language
param([string]$SourcePath, [string]$CopyPath)

$ErrorActionPreference = 'Stop'
$errors = $null
$ast = [Parser]::ParseFile($SourcePath, [ref]$null, [ref]$errors)
if ($errors) { throw $errors }
$edits = @{}
function Add-Probe([int]$Offset, [string]$Code) {
    $edits[$Offset] = $edits[$Offset] + $Code
}

function Add-Condition($Expr) {
    # Keep short-circuit semantics by wrapping each operand separately.
    if ($Expr -is [BinaryExpressionAst] -and $Expr.Operator -in 'And', 'Or') {
        Add-Condition $Expr.Left
        Add-Condition $Expr.Right
        return
    }
    $span = $Expr.Extent
    $id = "B$($span.StartLineNumber).$($span.StartColumnNumber)"
    "L$($span.StartLineNumber)"
    "$id.True"
    "$id.False"
    Add-Probe $span.StartOffset "(Measure-Outcome '$id' ([bool]("
    Add-Probe $span.EndOffset ')))'
}

$start = $ast.EndBlock.Statements[0].Extent.StartOffset
Add-Probe $start @'
function Write-Hit($Id) {
    [IO.File]::AppendAllText("$env:COVERAGE_DIR/install.ps1.hits", "$Id`n")
}
function Measure-Outcome($Id, [bool]$Value) {
    Write-Hit ("L" + $Id.Split(".")[0].Substring(1))
    Write-Hit "$Id.$Value"
    return $Value
}
'@
Add-Probe $start "`n"

foreach ($param in $ast.ParamBlock.Parameters) {
    if ($param.DefaultValue) {
        $line = $param.Extent.StartLineNumber
        "L$line"
        "B$line.default"
        "B$line.bound"
        $name = $param.Name.VariablePath.UserPath
        Add-Probe $start "if (`$PSBoundParameters.ContainsKey('$name')) { Write-Hit B$line.bound } else { Write-Hit B$line.default; Write-Hit L$line }; "
    }
}

$statements = $ast.FindAll({ param($n) $n -is [StatementAst] }, $true)
foreach ($s in $statements) {
    if ($s.Parent -isnot [NamedBlockAst] -and $s.Parent -isnot [StatementBlockAst]) { continue }
    if ($s -is [LoopStatementAst] -or $s -is [TryStatementAst]) {
        throw 'Extend the coverage probes before adding loops or exception handlers'
    }
    $line = $s.Extent.StartLineNumber
    "L$line"
    Add-Probe $s.Extent.StartOffset "Write-Hit L$line; "
    if ($s -is [IfStatementAst]) {
        foreach ($clause in $s.Clauses) {
            $condition = $clause.Item1
            $element = $condition.PipelineElements[0]
            if ($element -is [CommandExpressionAst]) { Add-Condition $element.Expression }
            else { Add-Condition $condition }
        }
    }
    if ($s -is [SwitchStatementAst]) {
        if (-not $s.Default) { throw 'Add an unmatched switch probe' }
        foreach ($block in @($s.Clauses.Item2) + @($s.Default)) {
            $id = "B$($block.Extent.StartLineNumber).arm"
            $id
            Add-Probe ($block.Extent.StartOffset + 1) " Write-Hit '$id'; "
        }
    }
}
$text = [IO.File]::ReadAllText($SourcePath)
foreach ($offset in ($edits.Keys | Sort-Object -Descending)) {
    $text = $text.Insert($offset, $edits[$offset])
}
[IO.File]::WriteAllText($CopyPath, $text)
