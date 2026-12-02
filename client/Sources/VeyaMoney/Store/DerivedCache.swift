import Observation

// Figures worked out from your data (each month's spending, each group's balances and debts) are kept
// until something they're worked out from changes, instead of being worked out again from every payment
// and every group expense each time a screen asks; the Logger, Plan and Groups ask for them many times
// on every redraw.
//
// Each kind arms a one-shot watch on its inputs. Just before any input changes, the kept figures are
// dropped (synchronously, so code that reads a total right after logging a payment gets the new one),
// and the next read works them out again and re-arms the watch.
//
// If `isCounted`, `accountCounts`, `nets` or `debts` start reading another property of the store, add it
// to the matching `read…Inputs` below, or the kept figures can go stale.

extension AppStore {
    /// Everything `spendEntries` reads.
    private func readSpendInputs() {
        _ = txns; _ = groups; _ = accountIncluded; _ = accountDigits; _ = settings
    }

    /// Everything `nets` and `debts` read.
    private func readGroupInputs() {
        _ = groups; _ = groupExpenses; _ = settlements
    }

    /// Reads the inputs, so a screen showing a kept figure still updates when they change, and arms the
    /// watch that drops the kept spending.
    func trackSpendInputs() {
        readSpendInputs()
        guard !derivedSpendArmed else { return }
        derivedSpendArmed = true
        withObservationTracking { readSpendInputs() } onChange: { [weak self] in
            MainActor.assumeIsolated { self?.forgetSpend() }
        }
    }

    /// The same for group balances and debts.
    func trackGroupInputs() {
        readGroupInputs()
        guard !derivedGroupsArmed else { return }
        derivedGroupsArmed = true
        withObservationTracking { readGroupInputs() } onChange: { [weak self] in
            MainActor.assumeIsolated { self?.forgetGroupFigures() }
        }
    }

    private func forgetSpend() {
        derivedSpend = [:]
        derivedSpendArmed = false
    }

    private func forgetGroupFigures() {
        derivedNets = [:]
        derivedDebts = [:]
        derivedGroupsArmed = false
    }
}

// MARK: - Refilling from the server

extension AppStore {
    /// Sets a property only when the new value is different. A reload (every time you come back to the
    /// app) refills the whole store with what the server has, which is mostly what's already here:
    /// assigning an equal value still counts as a change, so every screen would redraw and the save
    /// that follows every change would run, for nothing.
    func refill<T: Equatable>(_ key: ReferenceWritableKeyPath<AppStore, T>, _ value: T) {
        if self[keyPath: key] != value { self[keyPath: key] = value }
    }
}
