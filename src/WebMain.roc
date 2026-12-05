app [handle] { pf: platform "../ports/browser/main.roc", engine: "../engine/main.roc", bi: "../bi/main.roc" }

import LiveTable

handle : Str, U32 -> Str
handle = |transcript, mode| {
    result = match mode {
        0 => LiveTable.menu(transcript)
        1 => LiveTable.table(transcript)
        _ => Err("Unknown browser operation")
    }
    match result {
        Ok(json) => json
        Err(message) => Json.to_str({ error: message })
    }
}
