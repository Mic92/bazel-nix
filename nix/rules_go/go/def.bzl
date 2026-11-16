"""The Go rules, making no targets. For projects whose dependencies
describe Go libraries beside the ones in the language of the project.
"""

def _nothing(**_kwargs):
    pass

go_binary = _nothing
go_library = _nothing
go_path = _nothing
go_source = _nothing
go_test = _nothing
gomock = _nothing
go_sdk = _nothing
go_rule = _nothing
go_context = _nothing
new_go_info = _nothing
go_cross_binary = _nothing
nogo = _nothing
