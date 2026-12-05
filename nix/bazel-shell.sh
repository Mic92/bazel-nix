#!@bash@
case "$PATH" in
  /no-such-path) export PATH=@toolPath@ ;;
  *@toolPath@*) ;;
  *) export PATH=$PATH:@toolPath@ ;;
esac
exec -a "$0" @bash@ "$@"
