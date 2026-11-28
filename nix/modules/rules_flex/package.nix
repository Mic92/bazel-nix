# The rule set builds flex from source. Projects that run the flex on
# PATH still take FlexLexer.h from its toolchain target.
{
  mkBazelModule,
  flex,
}:
mkBazelModule {
  package = flex;
  targets = [ "//flex:current_flex_toolchain" ];
}
