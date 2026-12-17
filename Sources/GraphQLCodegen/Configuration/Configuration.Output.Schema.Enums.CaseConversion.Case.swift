extension Configuration.Output.Schema.Enums.CaseConversion {
    public enum Case: String, Sendable {
        case lowerCamel // thisIsCamelCase
        case macro // THIS_IS_MACRO_CASE
    }
}
