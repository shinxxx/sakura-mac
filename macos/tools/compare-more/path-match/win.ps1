# PathMatchSpecW (shlwapi) for every pair: name<TAB>spec -> 0/1
param([string]$Pairs, [string]$Out)
Add-Type -Namespace W -Name S -MemberDefinition '[DllImport("shlwapi.dll", CharSet=CharSet.Unicode)] public static extern bool PathMatchSpecW(string f, string s);'
$sb = New-Object System.Text.StringBuilder
foreach ($l in [IO.File]::ReadAllLines($Pairs, [Text.Encoding]::UTF8)) {
	$c = $l.Split("`t")
	if ([W.S]::PathMatchSpecW($c[0], $c[1])) { [void]$sb.Append("1") } else { [void]$sb.Append("0") }
}
[IO.File]::WriteAllText($Out, $sb.ToString())
