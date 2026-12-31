import cf from 'cloudfront';

async function handler(event) {
    var request = event.request;
    var uri = request.uri;
    if (uri.startsWith('/ios/')) {
        // Same key for the full UTC billing month. The next month needs no re-enable job.
        var key = 'pause-' + new Date().toISOString().slice(0, 7);
        if (await cf.kvs().exists(key)) {
            return {
                statusCode: 503,
                statusDescription: 'Service Unavailable',
                headers: {'cache-control': {value: 'no-store'}}
            };
        }
    }
    if (uri.endsWith('/')) { request.uri += 'index.html'; }
    else if (!uri.split('/').pop().includes('.')) { request.uri += '/index.html'; }
    return request;
}
