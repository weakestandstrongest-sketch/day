import WebKit

extension WKWebView {
    /// もう使わないページの音と動画を、完全に止める。
    /// 読み込みを止めるだけでは動画は流れ続けるので、止めて、小窓も閉じて、ページごと空にする
    @MainActor
    func silenceForGood() {
        navigationDelegate = nil
        uiDelegate = nil
        stopLoading()
        pauseAllMediaPlayback(completionHandler: {})
        closeAllMediaPresentations(completionHandler: {})
        setAllMediaPlaybackSuspended(true, completionHandler: {})
        loadHTMLString("", baseURL: nil)
    }
}
