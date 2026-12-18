struct HTTPGenerationPlan {
    enum Mode {
        case getWithAutomaticPersistence
        case getWithRegisteredPersistence
        case getWithoutPersistence
        case postWithAutomaticPersistence
        case postWithRegisteredPersistence
        case postWithoutPersistence
    }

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

    var mode: Mode {
        switch (enablesGETQueries, persistence) {
        case (true, .automatic): .getWithAutomaticPersistence
        case (true, .registered): .getWithRegisteredPersistence
        case (true, .none): .getWithoutPersistence
        case (false, .automatic): .postWithAutomaticPersistence
        case (false, .registered): .postWithRegisteredPersistence
        case (false, .none): .postWithoutPersistence
        }
    }

    init(httpSupport: Configuration.Output.Support.HTTPSupport, hasSubscription: Bool) {
        self.enablesGETQueries = httpSupport.enableGETQueries
        self.includesSubscriptions = hasSubscription && httpSupport.subscriptionSupport
        self.persistence = httpSupport.persistedOperations
    }
}
