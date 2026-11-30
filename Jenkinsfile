pipeline {
  agent any

  options {
    timestamps()
    disableConcurrentBuilds()
    timeout(time: 20, unit: 'MINUTES')
    buildDiscarder(logRotator(numToKeepStr: '20'))
  }

  triggers { githubPush() }          // GitHub webhook -> build, no manual click

  environment {
    REGISTRY_USER = 'YOUR_DOCKERHUB_USERNAME'          // not a secret
    IMAGE_NAME    = "${REGISTRY_USER}/kanban-dashboard"
  }

  stages {
    stage('Checkout') {
      steps {
        checkout scm
        script {
          env.GIT_SHA   = sh(script: 'git rev-parse --short=7 HEAD', returnStdout: true).trim()
          env.IMAGE_TAG = "${env.BUILD_NUMBER}-${env.GIT_SHA}"
          currentBuild.displayName = "#${env.BUILD_NUMBER} ${env.GIT_SHA}"
        }
      }
    }

    stage('Docker Build') {
      steps {
        sh 'docker build --pull -t "$IMAGE_NAME:$IMAGE_TAG" .'
      }
    }

    stage('Registry Push') {
      steps {
        withCredentials([usernamePassword(credentialsId: 'dockerhub-creds',
                                          usernameVariable: 'DH_USER',
                                          passwordVariable: 'DH_PASS')]) {
          sh '''
            echo "$DH_PASS" | docker login -u "$DH_USER" --password-stdin
            docker push "$IMAGE_NAME:$IMAGE_TAG"
            docker logout
          '''
        }
      }
    }

    stage('Deploy to EC2') {
      steps {
        withCredentials([usernamePassword(credentialsId: 'dockerhub-creds',
                                          usernameVariable: 'DH_USER',
                                          passwordVariable: 'DH_PASS')]) {
          sh '''
            echo "$DH_PASS" | docker login -u "$DH_USER" --password-stdin
            scripts/deploy.sh deploy "$IMAGE_NAME:$IMAGE_TAG"
            docker logout
          '''
        }
      }
    }

    stage('Health Check') {
      steps { sh 'scripts/verify.sh' }
    }
  }

  post {
    success {
      sh 'scripts/deploy.sh finalize'        // old container removed only now
      sh 'docker image prune -f || true'
      echo "SUCCESS: ${env.IMAGE_NAME}:${env.IMAGE_TAG} is live"
    }
    failure {
      echo "FAILED: rolling back"
      sh 'scripts/deploy.sh rollback || true'
      sh 'docker ps -a --filter name=kanban- || true'
      sh 'for c in kanban-blue kanban-green; do echo "--- $c"; docker logs --tail 50 $c 2>&1 || true; done'
    }
  }
}
