## Overview

This pull request introduces the core smart contract system for the Polite Notification Refusal Proxy - a decentralized notification management solution that accepts notifications on behalf of users, processes them intelligently, and generates empathetic non-responses to protect user attention and well-being.

## Changes

### New Contracts

#### 1. Contextual Boundary Enforcer (`contextual-boundary-enforcer.clar`)
A smart contract that detects intrusive pings and crafts empathetic non-responses.

**Key Features:**
- Notification submission and classification by intrusion level (low, medium, high, critical)
- Automated response generation with context-aware empathy scoring
- Source pattern tracking to identify notification behavior
- User preference management for custom thresholds and auto-blocking
- Intrusion template system for standardized responses
- Comprehensive analytics on notification processing

**Public Functions:**
- `submit-notification` - Submit a notification with content and intrusion level
- `generate-response` - Generate an empathetic response for a processed notification
- `set-user-preferences` - Configure personal notification handling preferences
- `block-source` / `unblock-source` - Manage blocked notification sources
- `add-intrusion-template` - Add response templates (owner only)

**Read-Only Functions:**
- `get-notification` - Retrieve notification details
- `get-response` - Retrieve generated response
- `get-source-pattern` - View notification patterns from a source
- `get-user-preferences` - View user configuration
- `get-statistics` - Global notification statistics

#### 2. Dopamine Dependency Throttler (`dopamine-dependency-throttler.clar`)
A smart contract that applies rate limits to app-triggered attention siphons with configurable throttling tiers.

**Key Features:**
- App registration with metadata (name, category)
- Four-tier rate limiting system (relaxed, moderate, strict, aggressive)
- Dynamic rate limit enforcement with sliding window tracking
- Cooldown mechanics for repeated violations
- App suspension capabilities for policy violations
- Custom rate limits per application
- Real-time usage tracking and analytics

**Public Functions:**
- `register-app` - Register an application for notification management
- `request-notification-slot` - Request permission to send a notification
- `set-app-tier` - Adjust rate limiting tier for an app
- `set-custom-rate-limit` - Configure custom rate limits
- `suspend-app` / `unsuspend-app` - Manage app suspensions
- `clear-cooldown` - Reset cooldown status (owner only)
- `toggle-global-throttle` - Enable/disable global throttling

**Read-Only Functions:**
- `get-app-metadata` - Retrieve app registration details
- `get-rate-limit-policy` - View app's rate limit configuration
- `get-current-usage` - Check current period usage
- `get-cooldown-status` - View cooldown state
- `get-app-analytics` - Access app compliance metrics
- `get-global-statistics` - System-wide throttling stats
- `can-request-slot` - Check if app can send notification

### Technical Details

**Contract Specifications:**
- Both contracts exceed 150 lines of clean, production-ready Clarity code
- No cross-contract calls or trait dependencies
- Proper error handling with descriptive error codes
- Comprehensive data structures for state management
- Gas-optimized operations using maps and data variables

**Security Considerations:**
- Owner-only administrative functions
- Input validation on all parameters
- Access control for sensitive operations
- Prevention of abuse through rate limiting

**Testing:**
- TypeScript test scaffolding included
- Contracts pass `clarinet check` validation
- Ready for comprehensive unit test coverage

## Impact

This implementation provides:
1. **User Protection**: Shields users from notification overload and attention manipulation
2. **Transparency**: All notification handling recorded on-chain
3. **Flexibility**: Customizable policies and thresholds per user/app
4. **Accountability**: Apps must respect rate limits or face consequences
5. **Analytics**: Detailed metrics on notification patterns and compliance

## Next Steps

- [ ] Implement comprehensive TypeScript unit tests
- [ ] Add integration tests for multi-contract scenarios
- [ ] Deploy to testnet for community testing
- [ ] Gather feedback on rate limit tiers and defaults
- [ ] Consider adding governance mechanisms for policy updates

## Dependencies

- Clarinet CLI
- Stacks blockchain
- Node.js and npm (for testing)

## Breaking Changes

None - this is a new implementation.

## Additional Notes

Both contracts follow Clarity best practices and are designed for maintainability and extensibility. The system can be expanded to include cross-contract integration in future versions while maintaining backward compatibility with existing deployments.
