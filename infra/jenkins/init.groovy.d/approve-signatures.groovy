import org.jenkinsci.plugins.scriptsecurity.scripts.ScriptApproval

def scriptApproval = ScriptApproval.get()
def signatures = [
    "new java.io.File java.lang.String",
    "method java.io.File exists",
    "new groovy.json.JsonSlurper",
    "method groovy.json.JsonSlurper parse java.io.File",
    // Used by the dropdowns that read the site registry and certificate folders
    "method java.io.File getName",
    "method java.io.File isDirectory",
    "method java.io.File isFile",
    "method java.io.File listFiles"
]

signatures.each { sig ->
    scriptApproval.approveSignature(sig)
}
scriptApproval.save()
