struct HTTPGenerationPlan {
    let enablesGETQueries: Bool
    let includesSubscriptions: Bool
    let persistence: Configuration.Output.Support.HTTPSupport.PersistedOperations?

    var allowsUnregisteredOperations: Bool {
        guard case .registered(let allowsUnregisteredOperations) = persistence else { return false }
        return allowsUnregisteredOperations
    }

    var registeredOnly: Bool {
        if case .registered(false) = persistence { return true }
        return false
    }

    var automatic: Bool {
        if case .automatic = persistence { return true }
        return false
    }

    init(httpSupport: Configuration.Output.Support.HTTPSupport, hasSubscription: Bool) {
        self.enablesGETQueries = httpSupport.enableGETQueries
        self.includesSubscriptions = hasSubscription && httpSupport.subscriptionSupport
        self.persistence = httpSupport.persistedOperations
    }
}
