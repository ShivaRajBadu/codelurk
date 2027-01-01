import Foundation

/// Gets one file and nothing else: no cookies, nothing kept, and nothing sent about the person or this Mac.
final class Fetch: NSObject, URLSessionDataDelegate {
    private var data = Data()
    private let limit: Int, done: (Data?) -> Void

    private init(_ limit: Int, _ done: @escaping (Data?) -> Void) { self.limit = limit; self.done = done }

    /// - Parameter patience: After so many seconds without a word, it gives up.
    static func get(_ url: URL, limit: Int, isPolite: Bool, patience: Double = 20, done: @escaping (Data?) -> Void) {
        let c = URLSessionConfiguration.ephemeral
        c.httpAdditionalHeaders = ["User-Agent": "CodeLurk", "Accept-Language": "en"]
        c.httpShouldSetCookies = false
        c.httpCookieAcceptPolicy = .never
        c.requestCachePolicy = .reloadIgnoringLocalCacheData
        c.timeoutIntervalForRequest = patience
        c.timeoutIntervalForResource = 600
        c.allowsConstrainedNetworkAccess = !isPolite
        let session = URLSession(configuration: c, delegate: Fetch(limit, done), delegateQueue: .main)
        session.dataTask(with: url).resume()
        session.finishTasksAndInvalidate() // Lets go of everything when it is done.
    }

    func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        completionHandler(newRequest.url?.scheme == "https" ? newRequest : nil)
    }
    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive r: URLResponse, completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let ok = (r as? HTTPURLResponse).map { $0.statusCode == 200 } ?? r.url?.isFileURL ?? false
        completionHandler(ok && r.expectedContentLength <= Int64(limit) ? .allow : .cancel)
    }
    func urlSession(_ s: URLSession, dataTask: URLSessionDataTask, didReceive new: Data) {
        if data.count + new.count > limit { dataTask.cancel() } else { data.append(new) }
    }
    func urlSession(_ s: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) { done(error == nil ? data : nil) }
}
