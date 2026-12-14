.pragma library

// Shared bridge between BarWidget.qml and Service.qml within omarchy-shell.
var publication = null
var listeners = new Set()

function notify() {
    for (var listener of Array.from(listeners))
        listener(publication ? publication.api : null)
}

function publish(api) {
    var token = { api: api }
    publication = token
    notify()
    return token
}

function clear(token) {
    if (!token || publication !== token) return
    publication = null
    notify()
}

function subscribe(listener) {
    listeners.add(listener)
    listener(publication ? publication.api : null)
    return function() { listeners.delete(listener) }
}
