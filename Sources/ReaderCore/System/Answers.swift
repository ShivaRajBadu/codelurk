/// Where everything that the engine says arrives. A window that doesn't live on the main queue names its own, before it asks anything.
public enum Answers {
    public static var queue = DispatchQueue.main
}
