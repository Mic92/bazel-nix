load(":packages.bzl", "PACKAGES")

def requirement(name):
    return str(Label("//" + name.replace("-", "_").replace(".", "_").lower() + ":pkg"))

all_requirements = [str(Label("//" + name + ":pkg")) for name in PACKAGES]
