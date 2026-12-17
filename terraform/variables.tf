variable "org" {
  description = "The Oddy organization, such as acme. vCluster mode must be on."
  type        = string
}

variable "app" {
  description = "The name of the app to create."
  type        = string
  default     = "github-runners"
}

variable "github_owner" {
  description = "The owner of the repository the runners take jobs of, such as acme."
  type        = string
}

variable "github_repo" {
  description = "The name of that repository, such as shop."
  type        = string
}

variable "runner_label" {
  description = "The label workflows ask for with runs-on."
  type        = string
  default     = "oddy"
}

variable "github_token" {
  description = "A GitHub token that may register runners on the repository."
  type        = string
  sensitive   = true
  ephemeral   = true
}

variable "github_token_version" {
  description = "Raise it to send a new github_token."
  type        = number
  default     = 1
}

variable "min_runners" {
  description = "Runners that wait for jobs at all times."
  type        = number
  default     = 2
}

variable "max_runners" {
  description = "The most runners when jobs queue. Each takes 1.75 CPUs and 3.75 GiB of the organization's limits."
  type        = number
  default     = 8
}
