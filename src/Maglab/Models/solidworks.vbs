Option Explicit
' Run only for a local part/assembly explicitly selected in the import dialog.
' Never save the source or change global STL preferences.
Dim app, doc, existing, source, dest, kind, errors, warnings, ok
source = WScript.Arguments(0)
dest = WScript.Arguments(1)
kind = 1
If LCase(Right(source, 7)) = ".sldasm" Then kind = 2
Set app = CreateObject("SldWorks.Application")
Set existing = app.GetOpenDocumentByName(source)
If Not existing Is Nothing Then WScript.Quit 3
errors = 0
warnings = 0
Set doc = app.OpenDoc6(source, kind, 3, "", errors, warnings)
If doc Is Nothing Then WScript.Quit 4
If LCase(doc.GetPathName()) <> LCase(source) Then WScript.Quit 5
On Error Resume Next
ok = False
If errors = 0 Then
    Set doc = app.ActivateDoc3(source, False, 0, errors)
    If Not doc Is Nothing And errors = 0 Then
        doc.ClearSelection2 True
        ok = doc.Extension.SaveAs(dest, 0, 3, Nothing, errors, warnings)
    End If
End If
app.CloseDoc source
On Error GoTo 0
If Not ok Or errors <> 0 Then WScript.Quit 6
