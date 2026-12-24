import Canvas

/// The kit's rows, for Find: a table's columns and rules (`RowFind`), an API's endpoints by method and full path
/// (`APIFind`), an endpoint standing alone's by the same (`EndpointFind`), a class's methods as they read (`ClassFind`), a state's
/// name and words (`StateFind`); a type's fields are `EngineeringTypesPlugin`'s. A plugin value of its own, after Find and the kit's
/// plugin, so a list without Find leaves it out.
public struct EngineeringFindPlugin: ListedPlugin {
    public init() {}
    public var id: PluginID { .engineeringFind }

    public func register(into registrar: inout PluginRegistrar) {
        registrar.service { RowTypeUsers(editor: $0) }
        RowFind.register(into: &registrar)
        APIFind.register(into: &registrar)
        EndpointFind.register(into: &registrar)
        ClassFind.register(into: &registrar)
        StateFind.register(into: &registrar)
    }
}
