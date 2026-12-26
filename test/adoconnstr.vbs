' adoconnstr.vbs: a Recordset opened with a connection string, for test/adoconnstr-gate.sh (Stained Glass OS wine-sg 9451)
On Error Resume Next
Set rs = CreateObject("ADODB.Recordset")
rs.Open "SELECT * FROM People ORDER BY Id", "Driver={SG ADO Mock}", 3, 3
WScript.Echo "open=" & Hex(Err.Number) : Err.Clear
WScript.Echo "state=" & rs.State
WScript.Echo "count=" & rs.RecordCount & "," & rs("Name")
WScript.Echo "conn_type=" & IsObject(rs.ActiveConnection)
WScript.Echo "conn_state=" & rs.ActiveConnection.State
rs("Age") = 31
rs.Update
WScript.Echo "update=" & Hex(Err.Number) : Err.Clear
rs.Close
Set rs2 = CreateObject("ADODB.Recordset")
rs2.ActiveConnection = "Driver={SG ADO Mock}"
WScript.Echo "put=" & Hex(Err.Number) : Err.Clear
WScript.Echo "put_type=" & IsObject(rs2.ActiveConnection)
rs2.Open "SELECT Name, Age FROM People WHERE Age > 30"
WScript.Echo "open2=" & Hex(Err.Number) & "," & rs2("Name") & "," & rs2("Age") : Err.Clear
rs2.Close
Set rs3 = CreateObject("ADODB.Recordset")
rs3.Open "SELECT * FROM People", "Driver={No Such Driver}"
WScript.Echo "bad=" & (Err.Number <> 0) & "," & rs3.State : Err.Clear
' the same from variables, which VBScript passes by reference
cs = "Driver={SG ADO Mock}"
Set v = CreateObject("ADODB.Recordset")
v.ActiveConnection = cs
WScript.Echo "var_put=" & Hex(Err.Number) : Err.Clear
v.Open "SELECT Name FROM People ORDER BY Id"
WScript.Echo "var_put_open=" & Hex(Err.Number) & "," & v("Name") : Err.Clear
v.Close
Set cn = CreateObject("ADODB.Connection")
cn.Open cs
Set w = CreateObject("ADODB.Recordset")
w.ActiveConnection = cn
WScript.Echo "obj_put=" & Hex(Err.Number) : Err.Clear
w.Open "SELECT Name FROM People ORDER BY Id"
WScript.Echo "obj_put_open=" & Hex(Err.Number) & "," & w("Name") : Err.Clear
w.Close
Set x = CreateObject("ADODB.Recordset")
Set x.ActiveConnection = cn
WScript.Echo "obj_set=" & Hex(Err.Number) : Err.Clear
Set x.ActiveConnection = Nothing
WScript.Echo "obj_unset=" & Hex(Err.Number) & "," & (x.ActiveConnection Is Nothing) : Err.Clear
' the variables are still what they were, and the connection still works after the recordsets are gone
Set v = Nothing : Set w = Nothing : Set x = Nothing
WScript.Echo "kept=" & cs & "," & cn.State
Set y = CreateObject("ADODB.Recordset")
y.Open "SELECT Name FROM People ORDER BY Id", cs
WScript.Echo "var_open=" & Hex(Err.Number) & "," & y("Name") : Err.Clear
y.Close
WScript.Echo "done=1"
