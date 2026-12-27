# The organisation policy in .github-private applies here; this file names who maintains
# the repository, the people the org rules mean by a maintainer.

path "*" {
  maintainers = [team("devoptix-maintainers")]
}

# Every repository runs the ticket check from main as part of its required check.
path "ticket/**" {
  maintainers = [team("infra")]
}
